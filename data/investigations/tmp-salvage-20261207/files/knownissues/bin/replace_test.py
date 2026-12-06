#!/usr/bin/env python3
"""Replace one Swift Testing test function (and its /// doc comment) with a comment block.

usage: replace_test.py <file> <testName> <commentFile>
The comment file holds plain lines; each is emitted as '// ' + line at the test's indentation.
A comment file whose first line is '@@SWIFT' is inserted verbatim (re-indented) instead.
"""
import sys

path, name, comment_path = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(path).read().split('\n')
start = None
for i, l in enumerate(lines):
    s = l.strip()
    if s.startswith('@Test') and ('func ' + name + '(') in s:
        start = i
        break
    if s.startswith('@Test') and i + 1 < len(lines) and ('func ' + name + '(') in lines[i + 1]:
        start = i
        break
if start is None:
    sys.exit('test not found: ' + name)
indent = lines[start][:len(lines[start]) - len(lines[start].lstrip())]
# include preceding doc comments / blank-free comment lines
doc = start
while doc > 0 and lines[doc - 1].strip().startswith('///'):
    doc -= 1
# find body end by brace counting from the line holding the opening brace
depth = 0
end = None
opened = False
for j in range(start, len(lines)):
    code = lines[j]
    # crude: ignore braces inside string literals by stripping simple "..." segments
    out = ''
    inq = False
    k = 0
    while k < len(code):
        c = code[k]
        if c == '\\' and inq:
            k += 2
            continue
        if c == '"':
            inq = not inq
        elif not inq:
            if code[k:k + 2] == '//':
                break
            out += c
        k += 1
    for c in out:
        if c == '{':
            depth += 1
            opened = True
        elif c == '}':
            depth -= 1
    if opened and depth == 0:
        end = j
        break
if end is None:
    sys.exit('end not found')
text = open(comment_path).read().rstrip('\n').split('\n')
if text and text[0] == '@@SWIFT':
    repl = [(indent + t) if t else '' for t in text[1:]]
else:
    repl = [indent + '// ' + t if t else indent + '//' for t in text]
lines[doc:end + 1] = repl
open(path, 'w').write('\n'.join(lines))
print('replaced %s lines %d-%d with %d lines' % (name, doc + 1, end + 1, len(repl)))
