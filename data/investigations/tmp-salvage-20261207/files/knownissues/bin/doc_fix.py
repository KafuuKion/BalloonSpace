import sys
path = sys.argv[1]
s = open(path).read()
def rep(old, new):
    global s
    assert s.count(old) == 1, (s.count(old), old[:60])
    s = s.replace(old, new)
rep("| (b) rewritten on the App's World, or setup/measurement corrected | 14 | expectations kept; all pass |",
    "| (b) rewritten on the App's World, or setup/measurement corrected | 13 | expectations kept; all pass |")
rep("| (c) open | 3 | still `withKnownIssue`, with the diagnosis in the message; plus a new App-World twin, also wrapped |",
    "| (c) open | 4 | still `withKnownIssue` (the crossing test now on the App's World), with the diagnosis in the message; plus a new App-World twin of the press test, also wrapped |")
rep("""After the review, 4 tests / 4 records stay known issues: SurfaceForceTests ×3 and
`ProductionReproTests.prodPressIndentsAboutTwoCentimetres`. That last test is new: the same defect on the App's World.""",
"""After the review, 5 tests / 5 records stay known issues: SurfaceForceTests ×3,
WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse and the new
`ProductionReproTests.prodPressIndentsAboutTwoCentimetres` (the press defect on the App's World).""")
# move crossing row out of (b) table
old_row_start = s.index("| WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse | both: leftmost vertex not past x 1.5 |")
old_row_end = s.index("\n", old_row_start) + 1
s = s[:old_row_start] + s[old_row_end:]
rep("Decision 150's one-way bead chain is superseded by the live material rope (`ensureMaterialRope`: \"Ordinary connections use the same live chain before any pointer gesture\"). Retired; R16 「中段拖弯带动两端、松手回弹」 is the new testRopeMidpointDragPullsBothEndsAndSpringsBack. RESULT_ROPE |",
    "Decision 150's one-way bead chain is superseded by the live material rope (`ensureMaterialRope`: \"Ordinary connections use the same live chain before any pointer gesture\"). Retired; R16 「中段拖弯带动两端、松手回弹」 is the new testRopeMidpointDragPullsBothEndsAndSpringsBack (App World: dragging the rope's middle 0.25 m moves both ends 394 mm; the 144 mm bend relaxes to 0.27 mm within 1 s of release) |")
rep("""| SurfaceForceTests.testPressIndentsAboutTwoCentimetres, testPullBulgesOutward, testCursorPullFollowsTheCursorInBothDirections; new ProductionReproTests.prodPressIndentsAboutTwoCentimetres |""",
"""| WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse (decision 172) | ref and App: leftmost vertex not past x 1.5 | See "Window crossing" below. Rewritten on the App's World with a window spanning the balloon's height, still wrapped |
| SurfaceForceTests.testPressIndentsAboutTwoCentimetres, testPullBulgesOutward, testCursorPullFollowsTheCursorInBothDirections; new ProductionReproTests.prodPressIndentsAboutTwoCentimetres |""")
rep("""The fades do not explain it:""", """Surface force: the fades do not explain it:""")
rep("""patch. Re-gating the numbers needs the user's feel check.
""", """patch. Re-gating the numbers needs the user's feel check.

Window crossing (decision 172: a window that sweeps through a balloon between samples must push it ahead, not pass
through). The input is a 0.9 m jump in one 1/60 s sample, a fast flick. At 60 Hz capture `WindowFrameInterpolator`
passes it through unchanged, so the App can reach it. The old 0.4 m window was shorter than today's 0.38 m-tall
round at that position: y 0.688..1.070, so the top 70 mm was outside the window's path. That part is test
construction. With a window spanning the whole balloon, `stepOwned` throws `selected_dry_reference` (selected dry
target pose refused, "nonpositive numerical area"): the sweep presses the whole outline onto the leading face. With
the old window it does not throw and pushes the body at vx 5.9 m/s, but 37 of 166 vertices end behind the window and
9 inside it, with 4 outline crossings of the window faces. The overlap clears within about 30 frames (leftmost x
1.758). The reference World behaves the same way (9 behind, 15 inside). The sweep transport, area refusal and
contact paths are in threads O/L/K's regions; not changed here.
""")
rep("""- Window crossing: RESULT_CROSSING_NOTE
""", """- Window sweep (threads O/L/K): see "Window crossing" above. A whole-balloon one-frame sweep makes `stepOwned` throw.
""")
assert "RESULT_" not in s, s[s.index("RESULT_")-100:s.index("RESULT_")+50]
open(path, "w").write(s)
print("ok")
