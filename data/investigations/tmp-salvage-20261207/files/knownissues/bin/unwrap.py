#!/usr/bin/env python3
"""Remove the `try withKnownIssue(...) {` wrapper inside one test: drop the wrapper line and its
closing brace, de-indent the body by 4 spaces. usage: unwrap.py <file> <testName>"""
import sys

path, name = sys.argv[1], sys.argv[2]
lines = open(path).read().split('\n')
start = None
for i, l in enumerate(lines):
    if '@Test' in l and ('func ' + name + '(') in l:
        start = i
        break
    if '@Test' in l and i + 1 < len(lines) and ('func ' + name + '(') in lines[i + 1]:
        start = i + 1
        break
if start is None:
    sys.exit('test not found')
w = None
for j in range(start, start + 4):
    if 'withKnownIssue(' in lines[j]:
        w = j
        break
if w is None:
    sys.exit('wrapper not found')
if not lines[w].rstrip().endswith('{'):
    sys.exit('wrapper line does not end with {: ' + lines[w])
indent = len(lines[w]) - len(lines[w].lstrip())
# find closing brace at the wrapper's indentation
end = None
for k in range(w + 1, len(lines)):
    l = lines[k]
    if l.strip() == '}' and len(l) - len(l.lstrip()) == indent:
        end = k
        break
if end is None:
    sys.exit('close not found')
body = []
for l in lines[w + 1:end]:
    body.append(l[4:] if l.startswith(' ' * (indent + 4)) else l)
lines[w:end + 1] = body
open(path, 'w').write('\n'.join(lines))
print('unwrapped %s (%d body lines)' % (name, len(body)))
