# W72: a rotation settings change does not refresh the bodies already held (only later presses see it), so the order of
# setHandRotation and beginHand matters.
FILE = "World.swift"
REPLACEMENTS = [("""        hands.setRotation(settings)
        for b in bodies.indices { refreshOrientation(body: b, renewed: nil) }""",
                 """        hands.setRotation(settings)""")]
