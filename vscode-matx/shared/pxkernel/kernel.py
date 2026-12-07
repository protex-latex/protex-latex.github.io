# -*- coding: utf-8 -*-
"""ProTeX カーネルの入口: python kernel.py  (標準入力で RUN:/FRAME: を受け取る)"""
import sys, os, io, json, base64, traceback
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf8', errors='replace', line_buffering=True) if False else sys.stdout
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import core
from core import *
import builtins_wl
import plots
import builtins2
import plots2
import builtins3
import patterns
from parser import parse, ParseError


def show(v):
    if v is None:
        return
    if isinstance(v, Gfx):
        if v.mesh:
            emit('x3d', v.mesh)
        else:
            emit('png', base64.b64encode(v.draw('png', 110)).decode())
        return
    if isinstance(v, Image):
        emit('png', base64.b64encode(v.png).decode())
        return
    emit('text', wl(v))
    t = tex_of(v)
    if t:
        emit('tex', t)


def run(code):
    try:
        prog = parse(code)
    except ParseError as e:
        emit_line('Syntax::sntx: ' + str(e))
        return
    for stmt in prog:
        try:
            quiet = stmt[0] == 'call' and stmt[1] == ('sym', 'CompoundExpression') and stmt[2][-1] == ('sym', 'Null')
            v = core.ev(stmt, GLOBAL)
            if not quiet:
                show(v)
        except Exception as e:
            if os.environ.get('PXDEBUG'):
                traceback.print_exc()
            emit_line('%s::error: %s' % (type(e).__name__, e))


def main():
    emit_line('<<PXREADY>>')
    stdin = sys.stdin.buffer
    while True:
        line = stdin.readline()
        if not line:
            break
        line = line.decode('utf8').strip()
        if line == 'QUIT':
            break
        if line.startswith('RUN:'):
            run(base64.b64decode(line[4:]).decode('utf8'))
            emit_line('<<PXEND>>')
        elif line.startswith('FRAME:'):
            try:
                plots.frame_request(json.loads(base64.b64decode(line[6:]).decode('utf8')))
            except Exception as e:
                emit_line('FrameError::error: %s' % e)
            emit_line('<<PXEND>>')


if __name__ == '__main__':
    main()
