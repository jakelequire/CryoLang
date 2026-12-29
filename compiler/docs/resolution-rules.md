# Name resolution: the five rules and the doors

Normative. This is what "names are resolved correctly" means for the
compiler in `compiler/src`, stated as rules a change can be checked against.
Where the code breaks one, the code is the defect.

## The five rules

1. **Every written name is resolved once, where it is written.** The name
   layer records, under the identity of the node that carries it, a
   definition, or refuses it at that spot; HIR lowering copies the answer
   onto the HIR node it makes, and from there it travels with the node. No
   later pass looks a name up again from its text. A consumer
   that finds an unanswered node treats it as a hard error, never as a cue to
   try another lookup.  A name put together with `$` is resolved once too,
   when it is put together, in the scope the `$` is written in.
   Code made from text while compiling arrives later as a whole new piece,
   which is frozen as soon as it is made; no node that was there before
   changes.  Code made from text is written where it is placed: its names
   are resolved once, in the scope of that place, when the piece arrives. A name an
   earlier answer covers is never looked up again.  A stage that writes a
   name-bearing node of its own - a derived implementation, a C import - knows what it refers
   to, so it creates the node already answered.
2. **Stores are keyed by identity.** Every write into a declaration store
   takes its key from a definition, type or module identity, or from a door.
3. **A spelling reaches a lookup only through a door** from the list below.
4. **Identities are opaque.** The text an identity hands back (a path, a
   leaf, a display name) never feeds a lookup key.
5. **The answers are right.** Not mechanically checkable; a committed corpus
   of resolution shapes with expected answers stands in for it.

```cryo
// Rule 3, refused: a spelling reaches the store outside a door.
const t: TypeRef = types_by_name.get(&intern("Point"));

// Allowed: the name was bound where it was written; the table is asked by
// the identity the answer carries.
const k: DefKind = defs.kind_of(node.def);

// Rule 4, refused: identity text rebuilt into a key.
const key: SymbolStr = intern(table.shown(defs.path_of(d)) + "::new");
```

A definition's path or leaf is read as a `DeclName`, whose text comes back
only through `InternTable::shown` (for a message or a mangled symbol) and
`DeclName::spelling` (for a node synthesized to carry the name).  A named
type's display (`TypeArena::resolve_display_name`) is its declaration's
`DeclName` shown, and a function's linker symbol
(`DeclarationIndex::entry_symbol`) is a `MangledName`.

## The doors

A door is the one function where a spelling may become a binding, for one
kind of question.  The doors are the functions the table below lists; the
table is the normative list.

The kinds of door: the bare-identifier scope lookup and its
type-namespace twin; one door per member kind, each taking an owner identity
plus a leaf name; module-by-path (private to the module graph, which offers
its callers methods each named for the one kind of text it turns into a
module); the loader's path door, which turns a module path written in an
`import`, `export` or `module` line into the file it names, and matches a
body path's head against the file's imports and its continuation against
the namespaces files declare, before any module exists - discovery's
written paths are spellings (`SymbolStr`), and what the door answers is a
file, whose path keys discovery's own sets; the fixed
primitive and language-item table; the interner; and diagnostic suggestions,
whose result may flow only into message text.

No mechanical check enforces rules three and four.  They are held by
structure: each store keeps its names in private fields reachable only
through its door; tables are keyed by typed identities (`DefKey`,
`TypeKey`, `SymbolKey` and the rest), which a spelling's
number cannot fill; a definition's name is a `DeclName` and a link symbol a
`MangledName`, whose text comes back only through `InternTable::shown`;
and the named types' paths are sealed the same way.  A new accessor that
hands identity text out as a `SymbolStr`, or a table keyed by a raw number
or text, is a change a reviewer has to refuse.

Rule three is also held by visibility, one store at a time: a store's name
fields are `private` to the module whose file holds the store and its
door, so a lookup written by hand anywhere else is refused as a private
access (E0353), and every other reader asks for the name as text to print
or reads the store by identity.  Locked so far:

| store | file | its door(s) | readers outside |
|---|---|---|---|
| the scope ribs (`Scope`, `ScopeEntry`) | `compiler/src/compiler/resolver/resolver.cryo` | `scope-value`, `scope-type` | by identity: `Scope::binding_count`, `binding_at`, `Resolver::visible_bindings` (a scope's rib chain), `Resolver::scope_at` (the scope around a position in a module); a module's own binding by leaf: `Resolver::module_binding` |
| an enum type's variants (`EnumVariantInfo.name`) | `compiler/src/compiler/types/user_defined.cryo` | `member-variant` (`EnumType::variant_index`) | text for a message: `EnumVariantInfo::display_name` |
| the declaration index's families and module globals (`overload_index`, `func_type_refs`, `refused_methods`, `overload_func_family`, `overload_func_mangled`, `module_global_leaves`, `module_global_extern_syms`, `family_slot`) | `compiler/src/compiler/types/decl_index.cryo` | `member-function`; a global is asked for by its definition | none |
| the interner (`strings`, `lookup`) | `compiler/src/compiler/names/intern_table.cryo` | `intern` | `resolve`, `shown` |
| a struct's fields (`FieldInfo.name`) | `compiler/src/compiler/types/user_defined.cryo` | `member-field` (`StructType::field_position`, `FieldInfo::position_among`) | by position; the name sealed for a message or a synthesized node: `FieldInfo::decl_name` |
| the loader's namespace maps (`ModuleLoader.scanned_ns`, `ns_map`) | `compiler/src/compiler/modules/module_loader.cryo` | `loader-path` | none |
| the module graph's names (`ModuleInfo.name`, `namespace_name`; `ModuleGraph.name_index`, `module_defs`, `def_list`, `def_paths`) and each module's import list (`ModuleInfo.visible`) | `compiler/src/compiler/modules/module_graph.cryo` | `module-by-path` | by identity: `ModuleInfo::path`, `namespace_path`, `declares_namespace`, `ModuleGraph::imports`; a body path's modules through `ModuleGraph::modules_written_as`; text for a message, a mangled symbol or a manifest entry through `ModulePath::decl_name`; a declaration's canonical name, `module::leaf`, composed by `ModulePath::qualified` and nowhere else |
| the template registry's names (`TemplateEntry.name`) | `compiler/src/compiler/types/generic_registry.cryo` | none: the registry is asked by definition | text for a message: `TemplateEntry::display_name`; a mangled name is spelled from `leaf_name`, a `DeclName` |

<!-- doors -->
| door | function | file | kind |
|---|---|---|---|
| `scope-value` | `Resolver::lookup_value` | `compiler/src/compiler/resolver/resolver.cryo` | bare identifier to its binding, value namespace, which holds macros beside functions |
| `scope-attribute` | `Resolver::attribute_binding` | `compiler/src/compiler/resolver/resolver.cryo` | the name between `![` and `]` to its binding, attribute namespace, which holds the attributes that programs declare and nothing else |
| `scope-type` | `Resolver::type_binding` | `compiler/src/compiler/resolver/resolver.cryo` | written type name, or a type path's first segment, to its binding in the writer's ribs; the name layer's `NameResolver::type_spelling_res` asks it and reads the binding's kind, as do the name layer's other type questions (a generic parameter's shadowing, a path head's alias, an impl's target, a `new`, a struct literal's and an enum pattern's type, a value name that binds a type) |
| `scope-type` | `Resolver::type_res_in_scope` | `compiler/src/compiler/resolver/resolver.cryo` | written type name's leaf, type namespace, walking outward from an explicit scope: a module's own scope |
| `member-function` | `DeclarationIndex::lookup_family_entries` | `compiler/src/compiler/types/decl_index.cryo` | member: a function or method family, by owner and leaf; a generic type's own methods under the template itself (`FamilyOwner::Template`) |
| `member-export` | `Resolver::exports_named` | `compiler/src/compiler/resolver/resolver.cryo` | member: a module's public declarations, by the module and leaf, read off its export list |
| `member-field` | `StructType::field_position` | `compiler/src/compiler/types/user_defined.cryo` | member: a field of a struct in hand, by leaf, to its position among the struct's fields |
| `member-field` | `FieldInfo::position_among` | `compiler/src/compiler/types/user_defined.cryo` | member: a field among the fields in hand of a struct or of a template, by leaf, to its position there |
| `member-variant` | `EnumType::variant_index` | `compiler/src/compiler/types/user_defined.cryo` | member: an enum variant, by owner type and leaf |
| `trait-method` | `Declared::trait_item_slot` | `compiler/src/compiler/resolver/declared.cryo` | member: a trait's declared method, by trait identity and leaf, to its position in the trait |
| `member-constant` | `Declared::type_constant` | `compiler/src/compiler/resolver/declared.cryo` | member: a type's constant, by the owning type's definition (a primitive's included) and leaf - for a path `T::NAME` |
| `assoc-type` | `TraitDeclNode::assoc_type_index` | `compiler/src/compiler/AST/declaration.cryo` | member: a trait's associated type, by the trait's declaration and leaf, to its position among the trait's associated types |
| `module-by-path` | `ModuleGraph::module_named` | `compiler/src/compiler/modules/module_graph.cryo` | written module path to its module; a `vendor::<name>` path is first read as the package writing it means it (`PackageRoots::native_library`) |
| `module-by-path` | `ModuleGraph::module_path_over` | `compiler/src/compiler/modules/module_graph.cryo` | an import's written path to itself as a path to list modules within, when the graph holds a module at it or under it, whether or not it names a module (`import std::`) |
| `module-by-path` | `ModuleGraph::modules_in_view` | `compiler/src/compiler/modules/module_graph.cryo` | a path written in a body to the modules it names, among those the writing file can see: its own, the ones it imports, the prelude, or a package root written whole |
| `loader-path` | `ModuleLoader::resolve_import_path` | `compiler/src/compiler/modules/module_loader.cryo` | a module path written in an `import`, an `export` or a `module` line to the file of the module it names: a vendored library, a file declaring the namespace, or a file at the path on disk, only ever in a package the writing file's package may name (`PackageRoots::may_name`): its own, the standard library, a vendored library, and the dependencies its own cryoconfig declares; a `module` line's path (`PathLine::Declares`) only in the writing file's own package, looked for beside that file first |
| `loader-path` | `PackageRoots::native_library` | `compiler/src/compiler/modules/module_graph.cryo` | a `vendor::<name>` path to the C library of that name the writing file's own package declares (`[native.<name>]`), one exact name in one package's declarations |
| `loader-path` | `ModuleLoader::binding_of` | `compiler/src/compiler/modules/module_loader.cryo` | a body path's head to the import of the file that binds it |
| `loader-path` | `ModuleLoader::sub_module_file` | `compiler/src/compiler/modules/module_loader.cryo` | a path's continuation past an import binding to the file of the sub-module it names |
| `primitive` | `ResBase::is_primitive_spelling` | `compiler/src/compiler/names/res.cryo` | the fixed primitive table |
| `primitive` | `ResBase::primitive_of_alias` | `compiler/src/compiler/names/res.cryo` | the fixed primitive table: alias keywords |
| `primitive` | `ResBase::primitive_position` | `compiler/src/compiler/names/res.cryo` | the fixed primitive table: a primitive's position, which its definition is kept under |
| `lang-item` | `LangItem::named` | `compiler/src/compiler/names/lang_item.cryo` | the fixed language-item table: a `![language("name")]` directive's text to its item |
| `lang-item` | `LangItem::derivable_spelled` | `compiler/src/compiler/names/lang_item.cryo` | the fixed table of derivable traits: a `with [...]` entry's leaf as written to the item it generates |
| `lang-item` | `LangModule::is_written` | `compiler/src/compiler/names/lang_item.cryo` | the fixed table of modules the compiler imports on a program's behalf: whether an import's written path names one (the prelude a file already globs) |
| `lang-item` | `IntrinsicKind::from_name` | `compiler/src/compiler/names/intrinsic_kind.cryo` | the fixed intrinsic table: an `intrinsic function` declaration's name to the operation it lowers as |
| `intern` | `InternTable::intern` | `compiler/src/compiler/names/intern_table.cryo` | text to `SymbolStr` |
| `suggestion` | `find_best_candidate` | `compiler/src/compiler/diag/edit_distance.cryo` | "did you mean": result flows only into message text |
| `suggestion` | `ShadowedTypes::having` | `compiler/src/compiler/typeck/shadowed_types.cryo` | "import the type you meant": the paths, as text, of the types whose last segment is a refused access's type spelling and which own its member; result flows only into message text |
| `suggestion` | `Resolver::types_reachable_by_leaf` | `compiler/src/compiler/resolver/resolver.cryo` | a type's short name in a message: every type a file can reach under a leaf - its own declarations, its imports and the prelude, by the same outward walk as `scope-type`, and each imported module's public type under the leaf - so a message writes the leaf alone only when it names one type there; result flows only into message text |
<!-- /doors -->

What this table does not say: that the tree obeys rule three. Other
functions in `compiler/src` still look a spelling up - duplicates of a
door (the four family readers beside `lookup_family_entries`) and
lookups outside every
door. Those are conversions still to make: each becomes a door's body, a
caller of a door, or an identity lookup.
