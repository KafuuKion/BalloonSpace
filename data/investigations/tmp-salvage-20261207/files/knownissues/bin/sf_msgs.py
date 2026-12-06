import sys
path = sys.argv[1]
src = open(path).read()
old = 'withKnownIssue("Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts")'
assert src.count(old) == 3, src.count(old)
msgs = [
    'withKnownIssue("Open defect, both backends: the 1x (5 N) press indents 1.8 mm here and 0.37 mm on the App\'s World, not about 20 mm (Q44); no fade attenuates it, the local skin response is far stiffer (docs/reviews/known-issues-20261205.md)")',
    'withKnownIssue("Open defect, both backends: the 1x pull bulges less than 4 mm (0.68 mm on the App\'s World); same stiff local skin response as the press (docs/reviews/known-issues-20261205.md)")',
    'withKnownIssue("Open defect, both backends: pushing the cursor inward at 0.3 m/s moves the skin 1.7 mm here and 0.10 mm on the App\'s World, 2 mm needed; same stiff local skin response as the press (docs/reviews/known-issues-20261205.md)")',
]
for m in msgs:
    src = src.replace(old, m, 1)
open(path, "w").write(src)
print("ok")
