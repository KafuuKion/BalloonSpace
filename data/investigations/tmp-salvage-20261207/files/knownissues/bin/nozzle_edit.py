import sys, re
path = sys.argv[1]
src = open(path).read()
start = src.index("    /// NozzleSqueezeTests.testNozzleAgainstWallDoesNotOscillate on the App's World.\n")
end = src.index("    // MARK: - 2. grabbing a balloon resting on the floor")
block = src[start:end]
lines = block.split("\n")
out = []
skip_close = False
for ln in lines:
    if ln.startswith("        try withKnownIssue(\"production: nozzle tip"):
        continue
    out.append(ln)
# remove the closing brace of withKnownIssue: the line '        }' just before '    }' at the end
txt = "\n".join(out)
txt = txt.replace("\n        }\n    }\n\n", "\n    }\n\n", 1) if txt.rstrip().endswith("}") else txt
# dedent the body lines that were inside the closure (12 spaces -> 8)
res = []
inside = False
for ln in txt.split("\n"):
    if ln.startswith("    @Test func prodNozzleAgainstWallDoesNotOscillate"):
        inside = True; res.append(ln); continue
    if inside and ln == "    }":
        inside = False; res.append(ln); continue
    if inside and ln.startswith("    "):
        ln = ln[4:]
    res.append(ln)
txt = "\n".join(res)
doc_old = "    /// NozzleSqueezeTests.testNozzleAgainstWallDoesNotOscillate on the App's World.\n"
doc_new = doc_old + """    ///
    /// The tip is measured once the balloon has come to rest against the wall: 600 frames after the
    /// translate, then 600 frames. (2026-12-05, known-issue review, docs/reviews/known-issues-20261205.md: on
    /// this World the translated body still travels about 180 mm and lands near frame 270, so the old 300-frame
    /// wait put the landing bounce into the window, 5.4 mm. The full series decays monotonically: the tip's
    /// distance from its final pose is 4.9 mm at frame 300, 0.29 mm at 420, 0.018 mm at 540, and the body is
    /// still and asleep from frame 566 to 1500. A self-sustained nozzle oscillation keeps the vertices above
    /// `sleepMaxSpeed`, keeps the body awake and shows in this window. The 5 mm bound is unchanged.)
"""
txt = txt.replace(doc_old, doc_new, 1)
txt = txt.replace("            for _ in 0..<300 { try p.step() }\n        let lA", "XX", 1)
txt = txt.replace("        for _ in 0..<300 { try p.step() }\n        let lA = asset", "        for _ in 0..<600 { try p.step() }\n        let lA = asset", 1)
assert "for _ in 0..<600 { try p.step() }" in txt, "wait not replaced"
assert "withKnownIssue" not in txt
src = src[:start] + txt + src[end:]
open(path, "w").write(src)
print(txt)
