#!/usr/bin/env python3
"""Confere o balanceamento de (), [], {} em arquivos Dart (ignora strings e comentários).
Uso: python3 scripts/dart_balance.py arquivo1.dart arquivo2.dart
Não substitui o `flutter analyze`: só pega erro grosseiro de chaves."""
import sys

PAIRS = {')': '(', ']': '[', '}': '{'}


def check(path):
    s = open(path, encoding='utf-8').read()
    i, n = 0, len(s)
    stack = []  # (char, line)
    line = 1
    # pilha de contextos de string: ('str', quote, raw, triple) ; interpolação empilha chave especial
    str_stack = []
    while i < n:
        c = s[i]
        if c == '\n':
            line += 1
        if str_stack and str_stack[-1] is not None:
            q, raw, triple = str_stack[-1]
            if c == '\\' and not raw:
                i += 2
                continue
            if triple and s.startswith(q * 3, i):
                str_stack.pop(); i += 3; continue
            if not triple and c == q:
                str_stack.pop(); i += 1; continue
            if not raw and c == '$' and i + 1 < n and s[i + 1] == '{':
                stack.append(('${', line)); str_stack.append(None); i += 2; continue
            i += 1
            continue
        if s.startswith('//', i):
            j = s.find('\n', i)
            i = n if j < 0 else j
            continue
        if s.startswith('/*', i):
            j = s.find('*/', i + 2)
            seg = s[i:(n if j < 0 else j + 2)]
            line += seg.count('\n')
            i = n if j < 0 else j + 2
            continue
        raw = False
        k = i
        if c == 'r' and i + 1 < n and s[i + 1] in '\'"':
            raw = True; k = i + 1; c2 = s[k]
        else:
            c2 = c
        if c2 in '\'"':
            q = c2
            triple = s.startswith(q * 3, k)
            str_stack.append((q, raw, triple))
            i = k + (3 if triple else 1)
            continue
        if c in '([{':
            stack.append((c, line))
        elif c in ')]}':
            if c == '}' and stack and stack[-1][0] == '${':
                stack.pop()
                # volta ao contexto da string
                # a entrada None no str_stack marca "dentro da interpolação"
                if str_stack and str_stack[-1] is None:
                    str_stack.pop()
                i += 1
                continue
            if not stack or stack[-1][0] != PAIRS[c]:
                return f'{path}: "{c}" inesperado na linha {line}'
            stack.pop()
        i += 1
    if stack:
        return f'{path}: "{stack[-1][0]}" aberto na linha {stack[-1][1]} sem fechar'
    return None


bad = 0
for p in sys.argv[1:]:
    r = check(p)
    if r:
        print('ERRO ', r); bad += 1
    else:
        print('ok  ', p)
sys.exit(1 if bad else 0)
