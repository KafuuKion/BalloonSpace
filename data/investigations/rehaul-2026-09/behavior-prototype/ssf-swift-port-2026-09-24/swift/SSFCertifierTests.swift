// Unit fixtures of certifier paths that the recorded Python red controls and stage C do not reach: the C3 vertex-edge
// CCD on a degenerate (linear) contact equation, the identically collinear branch, and the quadratic branch next to
// them. Each fixture is a single moving edge (vertices 0, 1) and one moving vertex (2); the expected contacts are closed
// form. They test ccdContacts alone; how the D->N contacts feed the C3 verdict is tested by the dnContact asset fixtures
// of port_checks.py (jobs, review). `ssf selftest <out.json>` writes the result; `port_checks.py review` runs the same
// fixtures through the Python ccd_contacts and compares.

import Foundation

struct CCDFixture {
    let name: String
    let P0: [V2]
    let P1: [V2]
    let expected: [(t: Double, u: Double)]
    let branch: String
}

let CCD_FIXTURES: [CCDFixture] = [
    // fixed edge, vertex crossing it: c2 = 0 exactly, c1 != 0, root -c0 / c1 = 0.5
    CCDFixture(name: "linear_cross", P0: [V2(0, 0), V2(1, 0), V2(0.5, 1)], P1: [V2(0, 0), V2(1, 0), V2(0.5, -1)],
               expected: [(0.5, 0.5)], branch: "linear r3"),
    // same, crossing the edge's line outside the edge (u = 2): no contact
    CCDFixture(name: "linear_miss", P0: [V2(0, 0), V2(1, 0), V2(2, 1)], P1: [V2(0, 0), V2(1, 0), V2(2, -1)],
               expected: [], branch: "linear r3, projection outside"),
    // vertex moving parallel to a fixed edge: c2 = c1 = 0, c0 != 0: no contact
    CCDFixture(name: "parallel_no_contact", P0: [V2(0, 0), V2(1, 0), V2(0.5, 1)], P1: [V2(0, 0), V2(1, 0), V2(0.7, 1)],
               expected: [], branch: "none"),
    // vertex sliding along a fixed edge: identically collinear, contact at t = 0
    CCDFixture(name: "collinear", P0: [V2(0, 0), V2(1, 0), V2(0.5, 0)], P1: [V2(0, 0), V2(1, 0), V2(0.7, 0)],
               expected: [(0.0, 0.5)], branch: "collinear r4"),
    // rotating edge and moving vertex: t^2 - 2 t + 0.5 = 0, t = 1 - sqrt(1/2), u = 1/sqrt(2)
    CCDFixture(name: "quadratic", P0: [V2(0, 0), V2(1, 0), V2(0.5, 0.5)], P1: [V2(0, 0), V2(0, 1), V2(0.5, -0.5)],
               expected: [(1 - 0.5.squareRoot(), 0.5.squareRoot())], branch: "quadratic r1/r2"),
]

func ccdSelfTest() -> (JSON, Bool) {
    var rows: [JSON] = []
    var allOK = true
    for f in CCD_FIXTURES {
        let h = ccdContacts(f.P0, f.P1, [(0, 1)], 3).sorted { $0.t < $1.t }
        var ok = h.count == f.expected.count
        if ok {
            for (c, e) in zip(h, f.expected) where abs(c.t - e.t) > 1e-12 || abs(c.u - e.u) > 1e-12 || c.vertex != 2 { ok = false }
        }
        allOK = allOK && ok
        rows.append(.obj([("name", .string(f.name)), ("branch", .string(f.branch)),
                          ("P0", .array(f.P0.map { .nums([$0.x, $0.y]) })), ("P1", .array(f.P1.map { .nums([$0.x, $0.y]) })),
                          ("expected", .array(f.expected.map { .nums([$0.t, $0.u]) })),
                          ("contacts", .array(h.map { .obj([("t", .num($0.t)), ("u", .num($0.u)), ("vertex", .int($0.vertex))]) })),
                          ("passed", .bool(ok))]))
    }
    return (.obj([("ccd", .array(rows)), ("allPassed", .bool(allOK))]), allOK)
}
