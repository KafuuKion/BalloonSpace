# usage: splitdiff.py diff out_selected out_rest idx,idx,...  (hunk indices, 0-based)
import sys
lines = open(sys.argv[1]).read().split("\n")
sel = set(int(x) for x in sys.argv[4].split(","))
header, hunks, cur = [], [], None
for l in lines:
    if l.startswith("@@"):
        cur = [l]; hunks.append(cur)
    elif cur is None:
        header.append(l)
    else:
        cur.append(l)
if hunks and hunks[-1] and hunks[-1][-1] == "": hunks[-1].pop()
def write(path, hs):
    open(path, "w").write("\n".join(header + [l for h in hs for l in h]) + "\n")
write(sys.argv[2], [h for i, h in enumerate(hunks) if i in sel])
write(sys.argv[3], [h for i, h in enumerate(hunks) if i not in sel])
print(len(hunks), "hunks")
