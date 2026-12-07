# -*- coding: utf-8 -*-
"""Wolfram 言語の式を読み取って、木 (タプル) にする。
木の形:  ('num', 文字列) ('str', 文字列) ('sym', 名前) ('slot', 番号) ('blank', 名前, 頭)
         ('call', 頭, [引数...]) ('list', [...]) ('part', 式, [添字...])
"""
import re

TOKEN = re.compile(r'''
  (?P<ws>[ \t\r]+)
 |(?P<comment>\(\*.*?\*\))
 |(?P<nl>\n)
 |(?P<num>(?:\d+\.?\d*|\.\d+)(?:\*\^[-+]?\d+)?)
 |(?P<str>"(?:[^"\\]|\\.)*")
 |(?P<slot>\#\#|\#\d*)
 |(?P<sym>[A-Za-z$][A-Za-z0-9$]*(?:`[A-Za-z0-9$]+)*)
 |(?P<blank>_{1,3})
 |(?P<op><\||\|>|===|=!=|//\.|@@@|\.\.\.|/;|/\.|//|->|:>|/@|@@|<=|>=|==|!=|&&|\|\||\+=|-=|\*=|/=|:=|\+\+|--|<>|;;|\[\[|[-+*/^=<>!&|;,.@:()\[\]{}'?×÷])
''', re.X | re.S)

PREC = {
    ';': 1, '=': 2, ':=': 2, '+=': 2, '-=': 2, '*=': 2, '/=': 2, '//': 3, '&': 4,
    '/.': 6, '//.': 6, '->': 7, ':>': 7, '/;': 7.5, '|': 10, '||': 8, '&&': 9,
    '===': 11, '=!=': 11, '==': 11, '!=': 11, '<': 11, '>': 11, '<=': 11, '>=': 11,
    '<>': 12, '+': 13, '-': 13, '*': 14, '/': 14, '.': 16, '^': 17,
    '@': 18, '/@': 18, '@@': 18, '@@@': 18, '!': 20,
}
RIGHT = {'/;', '=', ':=', '+=', '-=', '*=', '/=', '->', ':>', '^', '@', '/@', '@@', '@@@'}
START = {'num', 'str', 'slot', 'sym', 'blank'}


def named_char(m):
    import unicodedata
    n = m.group(1)
    special = {'Degree': '°', 'Times': '×', 'PlusMinus': '±', 'Infinity': '∞', 'Micro': 'µ', 'Angstrom': 'Å'}
    if n in special:
        return special[n]
    try:
        if n.startswith('Capital'):
            return unicodedata.lookup('GREEK CAPITAL LETTER ' + n[7:].upper())
        return unicodedata.lookup('GREEK SMALL LETTER ' + n.upper())
    except KeyError:
        return m.group(0)


class ParseError(Exception):
    pass


def tokenize(src):
    toks = []
    pos = 0
    depth = 0
    n = len(src)
    while pos < n:
        m = TOKEN.match(src, pos)
        if not m:
            raise ParseError('読み取れない文字: ' + repr(src[pos]))
        pos = m.end()
        k = m.lastgroup
        v = m.group(k)
        if k in ('ws', 'comment'):
            continue
        if k == 'nl':
            if depth == 0 and toks and not (toks[-1][0] == 'op' and toks[-1][1] not in (']', ')', '}', '!', '&', '++', '--')):
                toks.append(('nl', '\n'))
            continue
        if k == 'op':
            if v in ('(', '[', '{', '[['):
                depth += 2 if v == '[[' else 1
            elif v in (')', ']', '}'):
                depth -= 1
            if v == '×':
                v = '*'
            if v == '÷':
                v = '/'
        toks.append((k, v))
    toks.append(('end', ''))
    return toks


class Parser:
    def __init__(self, toks):
        self.t = toks
        self.i = 0

    def peek(self):
        return self.t[self.i]

    def next(self):
        tok = self.t[self.i]
        self.i += 1
        return tok

    def expect(self, v):
        tok = self.next()
        if tok[1] != v:
            raise ParseError('「%s」のはずが「%s」でした' % (v, tok[1] or '行末'))

    # --- 文の並び
    def program(self):
        out = []
        while True:
            while self.peek()[0] == 'nl':
                self.next()
            if self.peek()[0] == 'end':
                break
            e = self.expr(0)
            out.append(e)
            if self.peek()[0] not in ('nl', 'end'):
                raise ParseError('式の途中で読めなくなりました: 「%s」' % self.peek()[1])
        return out

    def expr(self, minp):
        left = self.prefix()
        while True:
            k, v = self.peek()
            if k == 'op' and v in ('[', '[['):
                # 呼び出し・添字は、いちばん強い
                if v == '[[':
                    self.next()
                    idx = self.args(']')
                    self.expect(']')
                    self.expect(']')
                    left = ('part', left, idx)
                else:
                    self.next()
                    args = self.args(']')
                    self.expect(']')
                    left = ('call', left, args)
                continue
            if k == 'op' and v == '!' and minp <= 20:
                nk = self.t[self.i + 1] if self.i + 1 < len(self.t) else ('end', '')
                if nk[0] in ('sym', 'num', 'str', 'slot') or (nk[0] == 'op' and nk[1] in ('(', '{', '!')):
                    pass
                self.next()
                left = ('call', ('sym', 'Factorial'), [left])
                continue
            if k == 'op' and v == "'" and left[0] == 'sym':
                n_ = 0
                while self.peek() == ('op', "'"):
                    self.next()
                    n_ += 1
                left = ('deriv', n_, left)
                continue
            if k == 'op' and v in ('++', '--'):
                self.next()
                left = ('call', ('sym', 'Increment' if v == '++' else 'Decrement'), [left])
                continue
            if k == 'op' and v == '&':
                if minp > 4:
                    break
                self.next()
                left = ('call', ('sym', 'Function'), [left])
                continue
            if k == 'op' and v == '//' and minp <= 3:
                self.next()
                f = self.expr(4)
                left = ('call', f, [left])
                continue
            if k == 'op' and v == ';':
                if minp > 1:
                    break
                self.next()
                nk = self.peek()
                if nk[0] in ('end', 'nl') or (nk[0] == 'op' and nk[1] in (')', ']', '}', ',')):
                    left = ('call', ('sym', 'CompoundExpression'), [left, ('sym', 'Null')])
                else:
                    right = self.expr(1)
                    if right[0] == 'call' and right[1] == ('sym', 'CompoundExpression'):
                        left = ('call', ('sym', 'CompoundExpression'), [left] + right[2])
                    else:
                        left = ('call', ('sym', 'CompoundExpression'), [left, right])
                continue
            if k == 'op' and v in PREC and v not in ('!', '&', ';'):
                p = PREC[v]
                if p < minp:
                    break
                self.next()
                right = self.expr(p if v in RIGHT else p + 1)
                left = self.make(v, left, right)
                continue
            # 暗黙の掛け算 (2x, x y, 2(x+1) ...)
            if (k in START or (k == 'op' and v in ('(', '{'))) and minp <= 14:
                right = self.expr(15)
                left = ('call', ('sym', 'Times'), [left, right])
                continue
            break
        return left

    def make(self, op, a, b):
        m = {'+': 'Plus', '*': 'Times', '^': 'Power', '==': 'Equal', '!=': 'Unequal', '<': 'Less', '>': 'Greater',
             '<=': 'LessEqual', '>=': 'GreaterEqual', '&&': 'And', '||': 'Or', '->': 'Rule', ':>': 'RuleDelayed',
             '/.': 'ReplaceAll', '//.': 'ReplaceRepeated', '=': 'Set', ':=': 'SetDelayed', '<>': 'StringJoin',
             '.': 'Dot', '/@': 'Map', '@@': 'Apply', '@@@': 'Apply1', '===': 'SameQ', '=!=': 'UnsameQ',
             '+=': 'AddTo', '-=': 'SubtractFrom', '*=': 'TimesBy', '/=': 'DivideBy', '/;': 'Condition', '|': 'Alternatives'}
        if op == '-':
            return ('call', ('sym', 'Plus'), [a, ('call', ('sym', 'Times'), [('num', '-1'), b])])
        if op == '/':
            return ('call', ('sym', 'Times'), [a, ('call', ('sym', 'Power'), [b, ('num', '-1')])])
        if op == '@':
            return ('call', a, [b])
        return ('call', ('sym', m[op]), [a, b])

    def args(self, close):
        out = []
        if self.peek()[1] == close and self.peek()[0] == 'op':
            return out
        while True:
            out.append(self.expr(1))
            k, v = self.peek()
            if k == 'op' and v == ',':
                self.next()
                continue
            break
        return out

    def prefix(self):
        k, v = self.next()
        if k == 'num':
            return ('num', v)
        if k == 'str':
            s = v[1:-1]
            if '\\' in s:
                s = re.sub(r'\\\[([A-Za-z]+)\]', named_char, s)
                s = s.replace('\\"', '"').replace('\\n', '\n').replace('\\\\', '\\')
            return ('str', s)
        if k == 'slot':
            return ('slot', 0 if v == '##' else (int(v[1:]) if len(v) > 1 else 1))
        if k == 'blank':
            head = None
            if self.peek()[0] == 'sym' and self.peek()[1] in ('Integer', 'Real', 'List', 'String', 'Symbol', 'Rational', 'Complex'):
                head = self.next()[1]
            bl = ('blank', None, head)
            if self.peek() == ('op', '?'):
                self.next()
                bl = ('ptest', bl, self.prefix())
            return bl
        if k == 'sym':
            nk = self.peek()
            if nk[0] == 'blank':
                self.next()
                head = None
                if self.peek()[0] == 'sym' and self.peek()[1] in ('Integer', 'Real', 'List', 'String', 'Symbol', 'Rational', 'Complex'):
                    head = self.next()[1]
                bl = ('blank', v.split('`')[-1], head)
                if self.peek() == ('op', '?'):
                    self.next()
                    bl = ('ptest', bl, self.prefix())
                return bl
            return ('sym', v.split('`')[-1])
        if k == 'op':
            if v == '(':
                e = self.expr(0)
                self.expect(')')
                return e
            if v == '<|':
                items = self.args('|>')
                self.expect('|>')
                return ('assoc', items)
            if v == '{':
                items = self.args('}')
                self.expect('}')
                return ('list', items)
            if v == '-':
                e = self.expr(15)
                if e[0] == 'num':
                    return ('num', '-' + e[1])
                return ('call', ('sym', 'Times'), [('num', '-1'), e])
            if v == '+':
                return self.expr(15)
            if v == '!':
                e = self.expr(10)
                return ('call', ('sym', 'Not'), [e])
        raise ParseError('ここに「%s」は置けません' % (v or '行末'))


def parse(src):
    return Parser(tokenize(src)).program()

