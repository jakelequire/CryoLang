"""How gdb and lldb show the values of a Cryo program: a text as its text, an
enum as the variant it is, a collection as what is in it.

In gdb:   source <stdlib>/debugger/cryo_values.py
In lldb:  command script import <stdlib>/debugger/cryo_values.py

The layouts are those of the standard library beside this file.
"""

LONGEST_TEXT = 4096
MOST_ITEMS = 2000


def kind_of(name, fields):
    """What a value of the type `name`, with the parts `fields`, is shown as."""
    if name.startswith("std::collections::string::String<"):
        return "string"
    if name == "std::core::str::Str":
        return "text"
    if name == "std::fs::path::Path":
        return "path"
    if name.startswith("std::fs::path::PathBuf<"):
        return "owned path"
    if name.startswith("std::collections::deque::Deque<"):
        return "deque"
    if name.startswith("std::collections::hashmap::HashMap<"):
        return "map"
    if name.startswith("std::collections::hashset::HashSet<"):
        return "set"
    if name.startswith("std::collections::btree_map::BTreeMap<"):
        return "ordered map"
    if name.startswith("std::alloc::box::Box<"):
        return "box"
    if name.startswith(("std::alloc::rc::Rc<", "std::alloc::arc::Arc<")):
        return "shared"
    if fields[:2] == ["ptr", "length"]:
        return "array"
    if fields and fields[0] == "variant" and len(fields) <= 2:
        return "enum"
    if name.startswith("(") and fields and fields[0] == "_0":
        return "tuple"
    return None


def quoted(data):
    """The bytes `data` as Cryo writes a text."""
    out = []
    for letter in data.decode("utf-8", "replace"):
        out.append({"\n": "\\n", "\r": "\\r", "\t": "\\t", "\0": "\\0", '"': '\\"', "\\": "\\\\"}.get(letter, letter))
    return '"' + "".join(out) + '"'


# What both debuggers are asked, by a value of either: `part(name)`, `number()`,
# `target()` of an address, `item(index)` of an address or an array, `read(count)`
# of the bytes at an address, `parts()` by their names, `is_null()`.


def text_of(value, kind):
    if kind in ("string", "owned path"):
        value = value.part("view")
    if kind in ("path", "owned path"):
        value = value.part("inner")
    length = value.part("length").number()
    if length <= 0:
        return '""'
    shown = quoted(value.part("bytes").read(min(length, LONGEST_TEXT)))
    return shown if length <= LONGEST_TEXT else shown + "..."


def count_of(value, kind):
    if kind == "set":
        value = value.part("map")
    if kind == "ordered map" and "length" not in value.parts():
        return None
    return value.part("length").number()


def items_of(value, kind):
    """What the collection `value` holds: pairs of a name and a value."""
    if kind == "array":
        start = value.part("ptr")
        return ((f"[{i}]", start.item(i)) for i in range(value.part("length").number()))
    if kind == "deque":
        start, room = value.part("buffer").part("ptr"), value.part("buffer").part("capacity").number()
        head = value.part("head").number()
        return ((f"[{i}]", start.item((head + i) % room)) for i in range(value.part("length").number()))
    if kind == "set":
        return ((f"[{i}]", entry.part("key")) for i, entry in enumerate(entries_of(value.part("map"))))
    if kind == "map":
        return pairs((entry.part("key"), entry.part("value")) for entry in entries_of(value))
    return pairs(ordered(value.part("root")))


def pairs(found):
    for i, (key, held) in enumerate(found):
        yield f"key {i}", key
        yield f"value {i}", held


def entries_of(map_value):
    buckets = map_value.part("buckets")
    for i in range(map_value.part("bucket_count").number()):
        entry = buckets.item(i)
        while not entry.is_null():
            yield entry.target()
            entry = entry.target().part("next")


def ordered(node):
    if node.is_null():
        return
    held = node.target()
    is_leaf = held.part("leaf").number() != 0
    for i in range(held.part("length").number()):
        if not is_leaf:
            yield from ordered(held.part("children").item(i))
        yield held.part("keys").item(i), held.part("values").item(i)
    if not is_leaf:
        yield from ordered(held.part("children").item(held.part("length").number()))


def held_by_variant(value):
    """The name of the variant the enum `value` is, and what it holds: a list of
    the values, by their positions."""
    name = value.part("variant").label()
    union = value.payload()
    if union is None or name not in union.parts():
        return name, []
    held = union.part(name)
    parts = held.parts()
    if parts and parts[0] == "_0" and held.is_of_variant(name):
        return name, [(part[1:], held.part(part)) for part in parts]
    return name, [("0", held)]


def shared_value(value):
    for part in ("inner", "block", "ptr"):
        if part in value.parts():
            address = value.part(part)
            return None if address.is_null() else address.target().part("value")
    return None


# ---- gdb ----

def set_up_gdb(gdb):
    class Value:
        def __init__(self, raw):
            self.raw = raw

        def part(self, name):
            return Value(self.raw[name])

        def parts(self):
            return [field.name for field in self.raw.type.strip_typedefs().fields()] if self.raw.type.strip_typedefs().code in (gdb.TYPE_CODE_STRUCT, gdb.TYPE_CODE_UNION) else []

        def number(self):
            return int(self.raw)

        def label(self):
            return str(self.raw)

        def target(self):
            return Value(self.raw.dereference())

        def item(self, index):
            return Value((self.raw + index).dereference() if self.raw.type.strip_typedefs().code == gdb.TYPE_CODE_PTR else self.raw[index])

        def read(self, count):
            return bytes(gdb.selected_inferior().read_memory(int(self.raw), count))

        def is_null(self):
            return int(self.raw) == 0

        def payload(self):
            fields = self.raw.type.strip_typedefs().fields()
            return Value(self.raw[fields[1]]) if len(fields) > 1 else None

        def is_of_variant(self, name):
            return (self.raw.type.name or "").endswith("::" + name)

    class Text:
        def __init__(self, value, kind):
            self.value, self.kind = value, kind

        def to_string(self):
            return text_of(self.value, self.kind)

    class Collection:
        def __init__(self, value, kind):
            self.value, self.kind = value, kind

        def to_string(self):
            count = count_of(self.value, self.kind)
            return None if count is None or self.kind == "array" and count > 0 else f"{count} in it" if count else "nothing in it"

        def children(self):
            for i, (name, held) in enumerate(items_of(self.value, self.kind)):
                if i >= MOST_ITEMS:
                    return
                yield name, held.raw

        def display_hint(self):
            return "map" if self.kind in ("map", "ordered map") else "array"

    class Variant:
        def __init__(self, value, kind):
            self.name, self.held = held_by_variant(value)

        def to_string(self):
            return self.name

        def children(self):
            return [(name, held.raw) for name, held in self.held]

        def display_hint(self):
            return "array" if self.held else None

    class Tuple:
        def __init__(self, value, kind):
            self.value = value

        def to_string(self):
            return None

        def children(self):
            return [(part, self.value.part(part).raw) for part in self.value.parts()]

        def display_hint(self):
            return "array"

    class Holder:
        def __init__(self, value, kind):
            self.held = shared_value(value) if kind == "shared" else None
            self.address = value.part("ptr") if kind == "box" else None

        def to_string(self):
            return "released" if self.held is None and (self.address is None or self.address.is_null()) else None

        def children(self):
            if self.held is not None:
                return [("value", self.held.raw)]
            return [("value", self.address.target().raw)] if self.address is not None and not self.address.is_null() else []

    shown_by = {
        "string": Text, "text": Text, "path": Text, "owned path": Text, "enum": Variant, "tuple": Tuple, "box": Holder, "shared": Holder,
        "array": Collection, "deque": Collection, "map": Collection, "set": Collection, "ordered map": Collection,
    }

    def cryo_values(raw):
        held = raw.type.strip_typedefs()
        if held.code in (gdb.TYPE_CODE_REF, gdb.TYPE_CODE_RVALUE_REF):
            raw = raw.referenced_value()
            held = raw.type.strip_typedefs()
        if held.code != gdb.TYPE_CODE_STRUCT:
            return None
        kind = kind_of(held.name or "", [field.name or "" for field in held.fields()])
        return shown_by[kind](Value(raw), kind) if kind else None

    gdb.pretty_printers[:] = [printer for printer in gdb.pretty_printers if getattr(printer, "__name__", "") != "cryo_values"]
    gdb.pretty_printers.append(cryo_values)


# ---- lldb ----

class LldbValue:
    def __init__(self, raw):
        self.raw = raw

    def part(self, name):
        return LldbValue(self.raw.GetChildMemberWithName(name))

    def parts(self):
        held = self.raw.GetType().GetCanonicalType()
        return [held.GetFieldAtIndex(i).GetName() or "" for i in range(held.GetNumberOfFields())]

    def number(self):
        return self.raw.GetValueAsSigned()

    def label(self):
        return self.raw.GetValue() or "?"

    def target(self):
        return LldbValue(self.raw.Dereference())

    def item(self, index):
        held = self.raw.GetType().GetCanonicalType()
        if held.IsArrayType():
            return LldbValue(self.raw.GetChildAtIndex(index))
        target = held.GetPointeeType()
        return LldbValue(self.raw.CreateValueFromAddress(f"[{index}]", self.raw.GetValueAsUnsigned() + index * target.GetByteSize(), target))

    def read(self, count):
        import lldb
        failed = lldb.SBError()
        found = self.raw.GetProcess().ReadMemory(self.raw.GetValueAsUnsigned(), count, failed)
        return found if failed.Success() and found else b""

    def is_null(self):
        return self.raw.GetValueAsUnsigned() == 0

    def payload(self):
        return LldbValue(self.raw.GetChildAtIndex(1)) if self.raw.GetType().GetCanonicalType().GetNumberOfFields() > 1 else None

    def is_of_variant(self, name):
        return (self.raw.GetTypeName() or "").endswith("::" + name)


def lldb_kind(raw):
    value = LldbValue(raw)
    return kind_of(raw.GetType().GetCanonicalType().GetName() or "", value.parts())


def lldb_summary(raw, _):
    raw = raw.GetNonSyntheticValue()
    kind = lldb_kind(raw)
    value = LldbValue(raw)
    if kind in TEXTS:
        return text_of(value, kind)
    if kind == "enum":
        return held_by_variant(value)[0]
    if kind in ("array", "deque", "map", "set"):
        count = count_of(value, kind)
        return f"{count} in it" if count else "nothing in it"
    return ""


class LldbParts:
    """What is inside a value that is not shown by its fields."""

    def __init__(self, raw, _):
        self.raw = raw
        self.held = []

    def update(self):
        self.held = []
        raw = self.raw.GetNonSyntheticValue()
        kind, value = lldb_kind(raw), LldbValue(raw)
        if kind == "enum":
            self.held = [(f"[{name}]", held) for name, held in held_by_variant(value)[1]]
        elif kind == "tuple":
            self.held = [(part, value.part(part)) for part in value.parts()]
        elif kind == "box":
            address = value.part("ptr")
            self.held = [] if address.is_null() else [("value", address.target())]
        elif kind == "shared":
            held = shared_value(value)
            self.held = [] if held is None else [("value", held)]
        elif kind in ("array", "deque", "map", "set", "ordered map"):
            for item in items_of(value, kind):
                if len(self.held) >= MOST_ITEMS:
                    break
                self.held.append(item)
        elif kind is None:
            self.held = [(part, value.part(part)) for part in value.parts()]
        return False

    def num_children(self):
        return len(self.held)

    def get_child_index(self, name):
        return next((i for i, (known, _) in enumerate(self.held) if known == name), -1)

    def get_child_at_index(self, index):
        if not 0 <= index < len(self.held):
            return None
        name, held = self.held[index]
        return held.raw.Clone(name) if held.raw.GetName() != name else held.raw

    def has_children(self):
        return bool(self.held)


def lldb_kind_of_type(held):
    held = held.GetCanonicalType()
    if held.IsReferenceType():
        held = held.GetDereferencedType().GetCanonicalType()
    fields = [held.GetFieldAtIndex(i).GetName() or "" for i in range(held.GetNumberOfFields())]
    return kind_of(held.GetName() or "", fields)


TEXTS = ("string", "text", "path", "owned path")


def lldb_is_text(held, _):
    return lldb_kind_of_type(held) in TEXTS


def lldb_has_parts(held, _):
    return lldb_kind_of_type(held) not in (None, *TEXTS)


def __lldb_init_module(debugger, _):
    import lldb
    by_function = lldb.eFormatterMatchCallback
    category = debugger.CreateCategory("cryo")
    options = lldb.eTypeOptionCascade
    summary = lldb.SBTypeSummary.CreateWithFunctionName(f"{__name__}.lldb_summary", options)
    text = lldb.SBTypeSummary.CreateWithFunctionName(f"{__name__}.lldb_summary", options | lldb.eTypeOptionHideChildren)
    parts = lldb.SBTypeSynthetic.CreateWithClassName(f"{__name__}.LldbParts", options)
    category.AddTypeSummary(lldb.SBTypeNameSpecifier(f"{__name__}.lldb_is_text", by_function), text)
    category.AddTypeSummary(lldb.SBTypeNameSpecifier(f"{__name__}.lldb_has_parts", by_function), summary)
    category.AddTypeSynthetic(lldb.SBTypeNameSpecifier(f"{__name__}.lldb_has_parts", by_function), parts)
    category.SetEnabled(True)


try:
    import gdb as _gdb
except ImportError:
    _gdb = None
if _gdb is not None:
    set_up_gdb(_gdb)
