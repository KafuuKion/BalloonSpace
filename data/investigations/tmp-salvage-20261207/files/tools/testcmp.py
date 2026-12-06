import re, sys
def parse(path):
    res = {}
    for line in open(path, errors='replace'):
        m = re.search(r'Test (\S+?\(\)) (passed|failed|skipped|was skipped)( after [0-9.]+ seconds)?( with (\d+) (known )?issues?)?', line)
        if m:
            name, st = m.group(1), m.group(2)
            if st == 'passed' and m.group(4):
                st = 'known'
            res[name] = st if st != 'was skipped' else 'skipped'
            continue
        m = re.search(r'Test (\S+?\(\)) skipped', line)
        if m: res[m.group(1)] = 'skipped'
    return res
a, b = parse(sys.argv[1]), parse(sys.argv[2])
from collections import Counter
print('old', sorted(Counter(a.values()).items()), len(a))
print('new', sorted(Counter(b.values()).items()), len(b))
for k in sorted(set(a) | set(b)):
    if a.get(k) != b.get(k):
        print(f'{k}: {a.get(k)} -> {b.get(k)}')
