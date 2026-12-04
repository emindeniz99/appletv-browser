"""Undo javascript-obfuscator's string-array encoding (base64 variant) as text.

Usage: python3 -I deobf.py <in.user.js> <out.js>

Reads the file as text and never runs any of it. Each string array is
decoded in Python, rotated until its checksum expression equals the target
(the expression is parsed with `ast` and only numbers, + - * /, unary minus
and calls to the array lookup are evaluated), and every `decoder(0x..)` call
is replaced by the string it returns. Prints counts, and the calls it could
not resolve, to stderr.
"""
import ast
import math
import re
import sys

ALPHA = 'abcdefghijklmnopqrstuvwxyz' 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' '0123456789+/='
H = r'_0x[0-9a-f]+'


def b64(s):
    out = bytearray()
    bc = bs = 0
    for ch in s:
        idx = ALPHA.find(ch)
        if idx < 0 or idx == 64:
            continue
        bs = bs * 64 + idx if bc % 4 else idx
        if bc % 4:
            out.append(0xFF & (bs >> ((-2 * (bc + 1)) & 6)))
        bc += 1
    return out.decode('utf-8', 'replace')


def js_parse_int(s):
    m = re.match(r'\s*([+-]?\d+)', s)
    return int(m.group(1)) if m else math.nan


def arith(expr, lookup):
    """Evaluate a checksum expression: numbers, + - * /, unary -, P(n)."""
    def ev(n):
        if isinstance(n, ast.Expression):
            return ev(n.body)
        if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)):
            return n.value
        if isinstance(n, ast.UnaryOp) and isinstance(n.op, (ast.USub, ast.UAdd)):
            v = ev(n.operand)
            return -v if isinstance(n.op, ast.USub) else v
        if isinstance(n, ast.BinOp) and isinstance(n.op, (ast.Add, ast.Sub, ast.Mult, ast.Div)):
            a, b = ev(n.left), ev(n.right)
            if isinstance(n.op, ast.Add):
                return a + b
            if isinstance(n.op, ast.Sub):
                return a - b
            if isinstance(n.op, ast.Mult):
                return a * b
            return a / b if b else math.nan
        if (isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id == 'P'
                and len(n.args) == 1 and isinstance(n.args[0], ast.Constant)):
            return lookup(n.args[0].value)
        raise ValueError('not arithmetic: ' + ast.dump(n)[:80])
    return ev(ast.parse(expr, mode='eval'))


src = open(sys.argv[1], encoding='utf-8').read()

arrays = {}
for name, body in re.findall(rf"function ({H})\(\)\{{(?:const|var|let) {H}=\[((?:'[^']*',?)*)\];", src):
    arrays[name] = [b64(x) for x in re.findall(r"'([^']*)'", body)]

decoders = {}  # decoder -> (array, offset)
for dec, arr, off in re.findall(
        rf"function ({H})\({H},{H}\)\{{(?:const|var|let) {H}=({H})\(\);return \1=function\({H},{H}\)\{{{H}={H}-(0x[0-9a-f]+);",
        src):
    decoders[dec] = (arr, int(off, 16))

alias = {d: d for d in decoders}
pairs = re.findall(rf"(?:^|[ ,;{{(}}\n])({H})=({H})(?=[,;])", src)
changed = True
while changed:
    changed = False
    for a, d in pairs:
        if d in alias and a not in alias:
            alias[a] = alias[d]
            changed = True

rot_re = re.compile(
    rf"\(function\({H},{H}\)\{{(?:const|var|let) [^;]*?\(\);while\(!!\[\]\)\{{try\{{(?:const|var|let) {H}=(?P<expr>.*?);"
    rf"if\({H}==={H}\)break;.*?\}}\((?P<arr>{H}),(?P<target>0x[0-9a-f]+)\)\)")
rotated, failed = 0, []
for m in rot_re.finditer(src):
    arr, target = m.group('arr'), int(m.group('target'), 16)
    dec = next((d for d, (a, _) in decoders.items() if a == arr), None)
    if dec is None or arr not in arrays:
        continue
    off = decoders[dec][1]
    expr = re.sub(rf"parseInt\({H}\((0x[0-9a-f]+)\)\)", r"P(\1)", m.group('expr'))
    a = arrays[arr]
    for _ in range(len(a) + 1):
        def lookup(i, a=a):
            j = i - off
            if not 0 <= j < len(a):
                raise IndexError
            return js_parse_int(a[j])
        try:
            v = arith(expr, lookup)
            if not (isinstance(v, float) and math.isnan(v)) and v == target:
                break
        except (IndexError, ZeroDivisionError):
            pass
        a.append(a.pop(0))
    else:
        failed.append(arr)
        continue
    rotated += 1


def lit(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n').replace('\r', '\\r') + "'"


unresolved = []


def sub(m):
    d = alias.get(m.group(1))
    if not d:
        return m.group(0)
    arr, off = decoders[d]
    i = int(m.group(2), 16) - off
    a = arrays.get(arr)
    if a is None or not 0 <= i < len(a):
        unresolved.append(m.group(0))
        return m.group(0)
    return lit(a[i])


out = re.sub(rf"({H})\((0x[0-9a-f]+)\)", sub, src)
prev = None
while prev != out:
    prev = out
    out = re.sub(r"'((?:[^'\\]|\\.)*)'\+'((?:[^'\\]|\\.)*)'", r"'\1\2'", out)
# obj['prop'] -> obj.prop, but not a class member name such as }['name'](){
out = re.sub(r"(?<=[\w$)\]])\['([A-Za-z_$][A-Za-z0-9_$]*)'\]", r".\1", out)
open(sys.argv[2], 'w', encoding='utf-8').write(out)
left = len(re.findall(rf"\b({H})\((0x[0-9a-f]+)\)", out))
print(f'arrays {len(arrays)} decoders {len(decoders)} aliases {len(alias)} rotated {rotated} '
      f'rotation-failed {failed} unresolved {len(unresolved)} hex-calls-left {left}', file=sys.stderr)
