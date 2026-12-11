"""Reads a WoW SavedVariables file: the `Name = { ... }` lines the game writes on /reload and logout.

    load(path) -> { "MarketwrightDB": {...}, ... }
    loads(text) -> the same, from text
    array(t)    -> a table's positional part (1, 2, 3, ...) as a list, in order

Tables come back as dicts. Keys are ints where the file has [123], strings where it has ["key"] or key. Values are
str, int, float, bool or None. Only what the game writes is read: no expressions, no functions.
"""
import re

_TOKEN = re.compile(r'''
    (?P<ws>\s+|--[^\n]*)
  | "(?P<str>(?:[^"\\]|\\.|\\\n)*)"
  | (?P<num>-?(?:1\.\#(?:INF|IND|QNAN|SNAN)|0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?
                |(?:inf|nan)(?![A-Za-z0-9_])))
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<punct>[{}\[\]=,;])
''', re.VERBOSE | re.DOTALL)

_ESC = re.compile(r'\\(\d{1,3}|.|\n)', re.DOTALL)
_SIMPLE = {'n': '\n', 't': '\t', 'r': '\r', 'a': '\a', 'b': '\b', 'f': '\f', 'v': '\v', '\\': '\\', '"': '"',
           "'": "'", '\n': '\n'}


def _unescape(raw):
    # the file is read as latin-1 so each byte is one character; a string's bytes are turned back into UTF-8 text
    if '\\' in raw:
        raw = _ESC.sub(lambda m: chr(int(m.group(1))) if m.group(1)[0].isdigit() else _SIMPLE.get(m.group(1), m.group(1)), raw)
    try:
        return raw.encode('latin-1').decode('utf-8')
    except UnicodeDecodeError:
        return raw.encode('latin-1').decode('utf-8', 'replace')


def _number(text):
    t = text.lower()
    if '#' in t:    # how a Windows build writes them: 1.#INF, -1.#INF, -1.#IND, 1.#QNAN
        return float('-inf' if t == '-1.#inf' else 'inf' if t == '1.#inf' else 'nan')
    if t.lstrip('-') in ('inf', 'nan'):
        return float(t)
    if '0x' in t:
        return int(t, 16)
    if '.' in t or 'e' in t:
        f = float(t)
        return int(f) if f.is_integer() and abs(f) < 2 ** 53 and 'e' not in t else f
    return int(t)


class ParseError(ValueError):
    pass


def _tokens(text):
    out = []
    pos, n = 0, len(text)
    match = _TOKEN.match
    while pos < n:
        m = match(text, pos)
        if not m:
            raise ParseError('unexpected %r at %d' % (text[pos:pos + 20], pos))
        pos = m.end()
        kind = m.lastgroup
        if kind == 'ws':
            continue
        if kind == 'str':
            out.append(('v', _unescape(m.group('str'))))
        elif kind == 'num':
            out.append(('v', _number(m.group('num'))))
        elif kind == 'name':
            w = m.group('name')
            if w == 'true':
                out.append(('v', True))
            elif w == 'false':
                out.append(('v', False))
            elif w == 'nil':
                out.append(('v', None))
            else:
                out.append(('n', w))
        else:
            out.append(('p', m.group('punct')))
    return out


def loads(text):
    try:
        return _loads(text)
    except IndexError:      # the tokens ran out inside a table or after an "="
        raise ParseError('the file ends early')


def _loads(text):
    toks = _tokens(text)
    i, n = 0, len(toks)
    out = {}

    def value(i):
        kind, v = toks[i]
        if kind == 'v':
            return v, i + 1
        if kind == 'p' and v == '{':
            return table(i + 1)
        raise ParseError('expected a value, got %r' % (v,))

    def table(i):
        t, pos = {}, 1
        while True:
            kind, v = toks[i]
            if kind == 'p' and v == '}':
                return t, i + 1
            if kind == 'p' and v == '[':
                key, i = value(i + 1)
                if toks[i] != ('p', ']') or toks[i + 1] != ('p', '='):
                    raise ParseError('bad key')
                val, i = value(i + 2)
                if isinstance(key, float) and key.is_integer():
                    key = int(key)
                t[key] = val
            elif kind == 'n' and i + 1 < n and toks[i + 1] == ('p', '='):
                val, i = value(i + 2)
                t[v] = val
            else:
                val, i = value(i)
                t[pos] = val
                pos += 1
            kind, v = toks[i]
            if kind == 'p' and v in (',', ';'):
                i += 1

    while i < n:
        kind, name = toks[i]
        if kind != 'n' or i + 1 >= n or toks[i + 1] != ('p', '='):
            raise ParseError('expected Name = at token %d' % i)
        val, i = value(i + 2)
        out[name] = val
    return out


def load(path):
    with open(path, 'rb') as f:
        return loads(f.read().decode('latin-1'))


def array(t):
    """A table's positional part as a list: t[1], t[2], ... until the first missing."""
    if isinstance(t, list):
        return t
    out, k = [], 1
    while isinstance(t, dict) and k in t:
        out.append(t[k])
        k += 1
    return out
