import csv, sys
# Compare per-frame CSVs of two runs on the columns both have (baseline lacks jag/jagN).
a_run, b_run = sys.argv[1], sys.argv[2]
fams = ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"]
scens = ["cycle", "neck0", "neck100", "hsqz", "hsqz0", "hsqz100"]
allsame = True
for f in fams:
    for s in scens:
        try:
            A = list(csv.DictReader(open(f"{a_run}/{f}/reqj-{f}-{s}.csv")))
            B = list(csv.DictReader(open(f"{b_run}/{f}/reqj-{f}-{s}.csv")))
        except FileNotFoundError:
            continue
        cols = [c for c in A[0].keys() if c in B[0]]
        diff = sum(1 for x, y in zip(A, B) for c in cols if x[c] != y[c])
        if diff or len(A) != len(B):
            allsame = False
            print(f"{f}/{s}: {diff} differing cells, rows {len(A)} vs {len(B)}")
print("ALL SAME" if allsame else "DIFFERENCES")
