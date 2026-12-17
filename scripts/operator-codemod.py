"""Rewrite method calls that an operator trait answers into the operator.

    python scripts/operator-codemod.py <method> <operator> <negated|-> <amp|keep> <file>...
    python scripts/operator-codemod.py --literals <file>...

Run, in this order, over the files that call each method:

    equals == != amp   compiler/src, tools/*/src and the test projects that
                       build against the compiler library
    plus   +  -  keep  compiler/src
    same   == != keep  compiler/src/compiler/interpret/{expressions,operations}.cryo
    same   == != amp   tools/CryoSmith/src
    --literals         compiler/src and tools/*/src

`recv.equals(arg)` becomes `recv == arg`, `!recv.equals(arg)` becomes
`recv != arg` when a negated operator is given, a leading `&` on the
argument is dropped with `amp`, and parentheses are added wherever the
operator would otherwise bind differently from the call it replaces.  A
call inside a string literal or a comment is left alone.  Every site it
cannot rewrite with certainty is printed and left as written.
"""

import re
import sys

IDENT = re.compile(r"[A-Za-z0-9_]")
SAFE_BEFORE = ("(", ",", "[", "{", "&&", "||", "?", ":", "=>", "return")
SAFE_AFTER = (")", ";", ",", "]", "}", "&&", "||", "?", ":", "=>", "{")
LOOSE = ("&&", "||", "?", "==", "!=", "<", ">", "<=", ">=", "=", "..", "|", "&", "^", "+=", "-=")


def code_mask(text):
    """True for each character that is code: not in a string, char or comment."""
    mask = [True] * len(text)
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            while i < n and text[i] != "\n":
                mask[i] = False
                i += 1
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            for k in range(i, end):
                mask[k] = False
            i = end
            continue
        if c == '"' or (c == "'" and i + 2 < n and (text[i + 2] == "'" or text[i + 1] == "\\")):
            quote = c
            mask[i] = False
            i += 1
            while i < n and text[i] != quote:
                if text[i] == "\\":
                    mask[i] = False
                    i += 1
                mask[i] = False
                i += 1
            if i < n:
                mask[i] = False
            i += 1
            continue
        i += 1
    return mask


def match_back(text, close):
    pairs = {")": "(", "]": "["}
    opener = pairs[text[close]]
    depth = 0
    i = close
    while i >= 0:
        if text[i] == text[close]:
            depth += 1
        elif text[i] == opener:
            depth -= 1
            if depth == 0:
                return i
        i -= 1
    return -1


def match_forward(text, mask, open_at):
    depth = 0
    i = open_at
    while i < len(text):
        if mask[i]:
            if text[i] in "([{":
                depth += 1
            elif text[i] in ")]}":
                depth -= 1
                if depth == 0:
                    return i
        i += 1
    return -1


def receiver_start(text, dot):
    i = dot - 1
    while i >= 0:
        c = text[i]
        if c in ")]":
            i = match_back(text, i)
            if i < 0:
                return -1
            i -= 1
            continue
        if IDENT.match(c):
            i -= 1
            continue
        if c == ".":
            i -= 1
            continue
        if c == ":" and i > 0 and text[i - 1] == ":":
            i -= 2
            continue
        if c in " \t\r\n" and i + 1 < dot and text[i + 1] == ".":
            i -= 1
            continue
        if c == ">":
            return -1
        break
    start = i + 1
    while start < dot and text[start] in " \t\r\n":
        start += 1
    return start


def previous_token(text, at):
    i = at - 1
    while i >= 0 and text[i] in " \t\r\n":
        i -= 1
    if i < 0:
        return ""
    for token in ("&&", "||", "=>", "return"):
        if text[max(0, i - len(token) + 1):i + 1] == token:
            if token == "return" and i - 6 >= 0 and IDENT.match(text[i - 6]):
                break
            return token
    if text[i] == "=" and i > 0 and text[i - 1] in "=!<>+-*/%&|^":
        return text[i - 1:i + 1]
    return text[i], i


def next_token(text, at):
    i = at
    while i < len(text) and text[i] in " \t\r\n":
        i += 1
    for token in ("&&", "||", "=>"):
        if text.startswith(token, i):
            return token
    return text[i] if i < len(text) else ""


def top_level_loose(argument):
    mask = code_mask(argument)
    depth = 0
    i = 0
    while i < len(argument):
        c = argument[i]
        if not mask[i]:
            i += 1
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif depth == 0:
            for op in LOOSE:
                if argument.startswith(op, i):
                    if op in ("&", "<", ">") and i == 0:
                        continue
                    if op == "&" and argument.startswith("&&", i):
                        continue
                    if op == ">" and i > 0 and argument[i - 1] in "-=":
                        continue
                    if op == "<" and i > 1 and argument[i - 2:i] == "::":
                        continue
                    return True
        i += 1
    return False


def is_atomic(argument):
    stripped = argument.strip()
    return re.fullmatch(r"[A-Za-z0-9_.:]+(\(.*\)|\[.*\])*([.][A-Za-z0-9_]+(\(.*\))?)*", stripped, re.S) is not None \
        and not top_level_loose(stripped) and "+" not in stripped and "-" not in stripped.replace("->", "")


def rewrite(text, method, operator, negated, strip_amp, path, report):
    needle = "." + method + "("
    out = text
    position = len(out)
    while True:
        dot = out.rfind(needle, 0, position)
        if dot < 0:
            break
        position = dot
        mask = code_mask(out)
        if not mask[dot]:
            continue
        open_at = dot + len(needle) - 1
        close = match_forward(out, mask, open_at)
        line = out.count("\n", 0, dot) + 1
        start = receiver_start(out, dot)
        if close < 0 or start < 0 or start >= dot:
            report.append(f"{path}:{line}: left as written (receiver or argument not found)")
            continue
        receiver = out[start:dot]
        argument = out[open_at + 1:close].strip()
        if argument == "" or "," in re.sub(r"\([^()]*\)|\[[^\[\]]*\]|<[^<>]*>", "", argument):
            report.append(f"{path}:{line}: left as written (argument list `{argument}`)")
            continue
        if strip_amp and argument.startswith("&") and not argument.startswith("&&"):
            argument = argument[1:].lstrip()
            if argument.startswith("mut "):
                argument = argument[4:]
        op = operator
        begin = start
        before = previous_token(out, start)
        before_text = before[0] if isinstance(before, tuple) else before
        if before_text == "!" and negated is not None:
            bang = before[1]
            if not (bang + 1 < len(out) and out[bang + 1] == "="):
                op = negated
                begin = bang
                before = previous_token(out, bang)
                before_text = before[0] if isinstance(before, tuple) else before
        if operator == "+":
            if not is_atomic(argument):
                argument = "(" + argument + ")"
        elif top_level_loose(argument):
            argument = "(" + argument + ")"
        expression = f"{receiver} {op} {argument}"
        after = next_token(out, close + 1)
        wrap = (before_text not in SAFE_BEFORE and before_text != "=") or after not in SAFE_AFTER
        if operator == "+":
            wrap = after in (".", "[", "as") or before_text in ("*", "/", "%", "-", "!", "&")
        if wrap:
            expression = "(" + expression + ")"
        out = out[:begin] + expression + out[close + 1:]
    return out


LITERAL_WRAPPER = re.compile(r'(==|!=) (str::)?Str::(from|new)\(("[^"\\]*")\)')


def drop_literal_wrappers(paths):
    """`text == Str::new("lit")` becomes `text == "lit"`: a `Str` or a
    `String` compares with a string literal by its bytes."""
    for path in paths:
        with open(path, encoding="utf-8", newline="") as handle:
            text = handle.read()
        changed = LITERAL_WRAPPER.sub(r"\1 \4", text)
        if changed != text:
            with open(path, "w", encoding="utf-8", newline="") as handle:
                handle.write(changed)


def main():
    if sys.argv[1] == "--literals":
        drop_literal_wrappers(sys.argv[2:])
        return
    method, operator, negated, amp = sys.argv[1:5]
    negated = None if negated == "-" else negated
    report = []
    for path in sys.argv[5:]:
        with open(path, encoding="utf-8", newline="") as handle:
            text = handle.read()
        changed = rewrite(text, method, operator, negated, amp == "amp", path, report)
        if changed != text:
            with open(path, "w", encoding="utf-8", newline="") as handle:
                handle.write(changed)
    for line in report:
        print(line)


main()
