import re,sys
# prints one line per test: status and known-issue count
for line in open(sys.argv[1],encoding='utf-8',errors='replace'):
    m=re.search(r'Test (\S+?\(.*?\)) (passed|failed)( after [0-9.]+ seconds)?( with (\d+) (known )?issues?)?',line)
    if m and 'with ' not in (m.group(1) or '') :
        name=m.group(1); st=m.group(2); n=m.group(5) or '0'; kind='known' if m.group(6) else ('issues' if m.group(4) else '')
        print(f"{name}\t{st}\t{n} {kind}".rstrip())
