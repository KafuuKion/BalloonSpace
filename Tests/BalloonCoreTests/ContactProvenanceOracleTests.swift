import XCTest
@testable import BalloonCore

// Independent Python oracle SHA d7670df1118e0fa05df64a84f482093bbd97aca7bc956f875959ec89353364df.
// Embedding adds no runtime source regeneration or filesystem dependency.
final class ContactProvenanceOracleTests: XCTestCase {
    func testReviewedPythonPairOracle79Cases() throws {
        let data=Self.oracle.data(using:.utf8)!
        let document=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let cases=try XCTUnwrap(document["cases"] as? [[String:Any]])
        XCTAssertEqual(cases.count,79)
        func points(_ value: Any?) throws -> [CoveragePoint] {
            try XCTUnwrap(value as? [[String]]).map { row in
                CoveragePoint(Double(bitPattern:try XCTUnwrap(UInt64(row[0],radix:16))),
                              Double(bitPattern:try XCTUnwrap(UInt64(row[1],radix:16))))
            }
        }
        func state(_ value: Any?) throws -> CoveragePairState? {
            guard let d=value as? [String:Any] else { return nil }
            switch try XCTUnwrap(d["kind"] as? String) {
            case "free":return .free
            case "unoriented":return .unoriented
            case "ordered":let c=try XCTUnwrap(d["chart"] as? [Int]);return .ordered(edge:c[0],sign:c[1])
            default:throw ContactLifecycleFailure(reason:"invalid_oracle_state")
            }
        }
        for c in cases {
            let name=try XCTUnwrap(c["name"] as? String)
            let a=try points(c["startBits"]),b=try points(c["endBits"])
            let binding=CoverageRequestBinding(startBits:a.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},
                endBits:b.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},key:CoveragePair(0,1,2,3),
                state:try state(c["state"]),generation:UInt64(try XCTUnwrap(c["generation"] as? Int)),
                bodyIncarnation:UUID(uuidString:"00000000-0000-0000-0000-000000000001")!,
                eligibilityPolicy:[1],topologyVersion:0,initializing:try XCTUnwrap(c["initializing"] as? Bool),
                maxDepth:try XCTUnwrap(c["maxDepth"] as? Int),maxNodes:try XCTUnwrap(c["maxNodes"] as? Int))
            let result=reviewedCoveragePairCertifier()(CoveragePairInput(start:a,end:b,binding:binding))
            XCTAssertEqual(result.state != nil,c["accepted"] as? Bool,name)
            XCTAssertEqual(result.state,try state(c["output"]),name)
            XCTAssertEqual(result.weakNodes,c["weakNodes"] as? Int,name)
            XCTAssertEqual(result.orderedNodes,c["orderedNodes"] as? Int,name)
        }
    }
    private static let oracle = #"""
{
  "schema": "independent-pair-oracle-v1",
  "scope": "Python expected data only; no Swift execution; original weak plus ordered, no fixed-axis extension",
  "cases": [
    {
      "name": "approach",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "3ff0000000000000"
        ],
        [
          "3fe0000000000000",
          "3ff0000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "plateau",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "same_departure",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "3ff0000000000000"
        ],
        [
          "3fe0000000000000",
          "3ff0000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "wrong_departure",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "bff0000000000000"
        ],
        [
          "3fe0000000000000",
          "bff0000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 38,
      "weakNodes": 1,
      "orderedNodes": 37,
      "pythonReason": "ordered_ordered_interval_unresolved"
    },
    {
      "name": "slide",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfd0000000000000",
          "0000000000000000"
        ],
        [
          "3fe8000000000000",
          "0000000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "finite_release",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "4000000000000000",
          "0000000000000000"
        ],
        [
          "4008000000000000",
          "0000000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "partial_rotation",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "0000000000000000",
          "bff0000000000000"
        ],
        [
          "0000000000000000",
          "3ff0000000000000"
        ],
        [
          "0000000000000000",
          "bfe0000000000000"
        ],
        [
          "0000000000000000",
          "3fe0000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 37,
      "weakNodes": 37,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "collapse",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "0000000000000000",
          "0000000000000000"
        ],
        [
          "0000000000000000",
          "0000000000000000"
        ],
        [
          "0000000000000000",
          "0000000000000000"
        ],
        [
          "0000000000000000",
          "0000000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 74,
      "weakNodes": 1,
      "orderedNodes": 73,
      "pythonReason": "ordered_ordered_interval_unresolved"
    },
    {
      "name": "wrong_departure_budget",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "bff0000000000000"
        ],
        [
          "3fe0000000000000",
          "bff0000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 36,
      "maxNodes": 1,
      "accepted": false,
      "output": null,
      "nodes": 1,
      "weakNodes": 1,
      "orderedNodes": 0,
      "pythonReason": "combined_pair_work_limit"
    },
    {
      "name": "wrong_departure_depth",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "bff0000000000000"
        ],
        [
          "3fe0000000000000",
          "bff0000000000000"
        ]
      ],
      "state": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "generation": 1,
      "initializing": false,
      "maxDepth": 0,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "ordered_ordered_interval_unresolved"
    },
    {
      "name": "cold_zero_0",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "unoriented",
        "chart": null
      },
      "nodes": 1,
      "weakNodes": 1,
      "orderedNodes": 0,
      "pythonReason": "weak_unoriented_contact"
    },
    {
      "name": "cold_zero_1",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "3ff0000000000000"
        ],
        [
          "3fe0000000000000",
          "3ff0000000000000"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 1,
      "weakNodes": 1,
      "orderedNodes": 0,
      "pythonReason": "weak_unoriented_release"
    },
    {
      "name": "cold_zero_-1",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "bff0000000000000"
        ],
        [
          "3fe0000000000000",
          "bff0000000000000"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 1,
      "weakNodes": 1,
      "orderedNodes": 0,
      "pythonReason": "weak_unoriented_release"
    },
    {
      "name": "cold_collinear_arrival",
      "startBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "4000000000000000",
          "0000000000000000"
        ],
        [
          "4008000000000000",
          "0000000000000000"
        ]
      ],
      "endBits": [
        [
          "bff0000000000000",
          "0000000000000000"
        ],
        [
          "3ff0000000000000",
          "0000000000000000"
        ],
        [
          "bfe0000000000000",
          "0000000000000000"
        ],
        [
          "3fe0000000000000",
          "0000000000000000"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "unoriented",
        "chart": null
      },
      "nodes": 1,
      "weakNodes": 1,
      "orderedNodes": 0,
      "pythonReason": "weak_zero_arrival_unoriented"
    },
    {
      "name": "cold_structural_reselection",
      "startBits": [
        [
          "3fb999999999999a",
          "3fc999999999999a"
        ],
        [
          "3fe6666666666666",
          "3fe999999999999a"
        ],
        [
          "3fe6666666666666",
          "3fe999999999999a"
        ],
        [
          "3fc999999999999a",
          "3ff199999999999a"
        ]
      ],
      "endBits": [
        [
          "3fb999999999999a",
          "3fc999999999999a"
        ],
        [
          "3fe6666666666666",
          "3fe999999999999a"
        ],
        [
          "3fe6666666666666",
          "3fe999999999999a"
        ],
        [
          "3fc999999999999a",
          "3ff199999999999a"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "ordered",
        "chart": [
          0,
          1
        ]
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_0",
      "startBits": [
        [
          "bfd9ca900f05fc30",
          "bff1362a524ceedc"
        ],
        [
          "3fd5c82e93f24090",
          "3fca53363deaec20"
        ],
        [
          "3fdf11f9998e8828",
          "bf8d328e57f47000"
        ],
        [
          "3ff0e52638f1a2b4",
          "bff91a689e7b4448"
        ]
      ],
      "endBits": [
        [
          "bfbb91de4e475540",
          "bfc6205d93cca4a0"
        ],
        [
          "bfd5aeab1c689400",
          "3fd60e31be56cc1c"
        ],
        [
          "3fe603cf35e180fe",
          "bfe69ea1a4285924"
        ],
        [
          "3fe968dd55da9d30",
          "bfe968e4f316743e"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_1",
      "startBits": [
        [
          "bfcafdf356b78730",
          "3fe0cb3b1d7fa1a0"
        ],
        [
          "bffb0afe32218096",
          "bfecbb1ba0b2f180"
        ],
        [
          "bff800c22c037b96",
          "3fd373ba871f3d48"
        ],
        [
          "bfdecf5a06195578",
          "3fe0062485bc8520"
        ]
      ],
      "endBits": [
        [
          "3fe83a4ceb58163c",
          "3ff7fb10b938023c"
        ],
        [
          "bfe9a2df689edf56",
          "bfe1b08e16a9d2a6"
        ],
        [
          "bfea47042e5a1d48",
          "3ff2f095c3fbca0c"
        ],
        [
          "bfe62e01677004b4",
          "bfc330bd8dc65b18"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_2",
      "startBits": [
        [
          "bffe44380d486bdc",
          "bff6f0fdd83ffaee"
        ],
        [
          "bfbf2edeee536f40",
          "bffcbb2a65e4cce8"
        ],
        [
          "bfea59977b9b18ac",
          "bfff4cd4b017aeb8"
        ],
        [
          "bff3042f9afb3bc4",
          "3ff99d3669c4ea8e"
        ]
      ],
      "endBits": [
        [
          "bff6d2ad61eb9c87",
          "bfdfe971f6cec2e4"
        ],
        [
          "bfc15ec6982ed040",
          "bff469e5fe534972"
        ],
        [
          "bff6b3165c3dd372",
          "c00793c2dec950a8"
        ],
        [
          "bfec0aa6b7de54c0",
          "400396e17472c572"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_3",
      "startBits": [
        [
          "bfeac2da0fe4a5fc",
          "3fe5aafd07b2444c"
        ],
        [
          "bfc43d0bc70d2d50",
          "3fc58a5f80b5c480"
        ],
        [
          "3fa4fa38b158a7c0",
          "bfff8ed512ce64d8"
        ],
        [
          "bfc471204a2f1330",
          "3fe013bf2627d608"
        ]
      ],
      "endBits": [
        [
          "bfea14f1c83e9426",
          "3fe3019ad2effc18"
        ],
        [
          "3fd5c27f49d7192c",
          "3fe280ef3f0b79fc"
        ],
        [
          "3fea4f27bc40b58a",
          "bffe2c8b093d4d16"
        ],
        [
          "3fe0ee78b0615744",
          "3ff099ae9b1997d8"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_4",
      "startBits": [
        [
          "bff82e61f5d81a0c",
          "3fd1ed230132d368"
        ],
        [
          "3fea1a34c2d7ef2c",
          "3ff0dbb0c211be0c"
        ],
        [
          "3ff32caa41923cb0",
          "3ffc8458adba80e0"
        ],
        [
          "bff56f82e4f77742",
          "bfe71be8e8bc71f0"
        ]
      ],
      "endBits": [
        [
          "bfec2fc7e6f0c7c8",
          "bfde87af29318be0"
        ],
        [
          "3f9e181bfe3af980",
          "3ff3debd77023cc2"
        ],
        [
          "3ffe3725730759d6",
          "3ffe991c4df062ea"
        ],
        [
          "bfe707a04d339f08",
          "bff9c099d5d3fc7f"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_5",
      "startBits": [
        [
          "3ff1ae593ff5019a",
          "3ff750c36a96c05e"
        ],
        [
          "3fd3a1a5e061c178",
          "3ffdf0889817d7fc"
        ],
        [
          "3ff283a0c89aedf0",
          "3fc2ed0fa9d7c630"
        ],
        [
          "bfd964c1ac62f1c0",
          "bfe93090f2fded40"
        ]
      ],
      "endBits": [
        [
          "3fd020293ae009e0",
          "3ffc5745868b050e"
        ],
        [
          "3ff40a3117e0b596",
          "4000118c8555ca9f"
        ],
        [
          "3fc5db2aa1c7d1e8",
          "3fe5231131b91fa2"
        ],
        [
          "bfe5b251c750c5d2",
          "bfe7a22499a67478"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 6,
      "weakNodes": 5,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_6",
      "startBits": [
        [
          "bff74b7dc72da0e6",
          "bfec23cb5a0ce440"
        ],
        [
          "3ff4d712a067c996",
          "bfc0eb67c8f5b380"
        ],
        [
          "3faf6dc09720ce00",
          "bff7bd2314c841ec"
        ],
        [
          "3febe3ad113bcd10",
          "3ff27b8abee4c7b6"
        ]
      ],
      "endBits": [
        [
          "bff303f7722ebfe0",
          "bffd3aefd569fcd3"
        ],
        [
          "3ff16e4eae179616",
          "3fd9eff15fd31204"
        ],
        [
          "bfa379b7591cfae0",
          "c00127790f763eb2"
        ],
        [
          "3fec9ea186463992",
          "3ff7ec11c793685a"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_7",
      "startBits": [
        [
          "3fb874e3ff4504a0",
          "3fc8b79cae4c52c0"
        ],
        [
          "bfe61fadbcf48b04",
          "3fed03bef32d71c0"
        ],
        [
          "bffcbf3b81d18560",
          "bff7e1220868af60"
        ],
        [
          "3ffc994134a8a2ee",
          "bfe97d1743720ec8"
        ]
      ],
      "endBits": [
        [
          "3fd1feae7f28173c",
          "3fc584a8b0bdd750"
        ],
        [
          "bff7ef000292d05b",
          "3fe255621ba52d4a"
        ],
        [
          "c005031228de7a94",
          "bff5b48e64dbea1e"
        ],
        [
          "4000f8af201bede5",
          "bff8a3a61485071f"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_8",
      "startBits": [
        [
          "3ff4ec0e04a92ccc",
          "bfed32acab1cf990"
        ],
        [
          "3ff3453ffdb1e9b6",
          "3fedd8fc4320aa28"
        ],
        [
          "bfd4fe0ac467e540",
          "bff752120329e204"
        ],
        [
          "3ffcdfd248de17ce",
          "3fe3b95e2a25bd28"
        ]
      ],
      "endBits": [
        [
          "3ffa67468e2fa385",
          "bfe24cb0b647d75e"
        ],
        [
          "3fd149d9897d2a90",
          "3ff823f9de41faee"
        ],
        [
          "bfeaf6ea6c8bd9d4",
          "bff4906bc8c1dea2"
        ],
        [
          "4000477117140ad9",
          "3fe4c0c296951814"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_9",
      "startBits": [
        [
          "bff1277234898872",
          "bffc074334c8e818"
        ],
        [
          "bff0ca9f3fa8b370",
          "bfe49cfe2f8d8018"
        ],
        [
          "3ffd758142bc9b7a",
          "bfe889c515fd402c"
        ],
        [
          "bfdcff8e86a077a0",
          "3fe3f17c6e869578"
        ]
      ],
      "endBits": [
        [
          "bfeecc5d761020ea",
          "c0013bba43564b88"
        ],
        [
          "bfcd4513c89c7a00",
          "bff2a0bee0c00cdc"
        ],
        [
          "3ffcb75592e80c84",
          "bfe3dffdce48b30a"
        ],
        [
          "3fd27987b21cb3e4",
          "bfcd306805816400"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_10",
      "startBits": [
        [
          "3ff7decbb79e7fc8",
          "bff955a9aeecaa18"
        ],
        [
          "bff90270cb24ea1e",
          "3fe12dc5b37335e4"
        ],
        [
          "bffcaf697887bff0",
          "bff4ebd7f8bd65a6"
        ],
        [
          "3fdadfdcb844de48",
          "3feb0a929f4ee3b4"
        ]
      ],
      "endBits": [
        [
          "3fec60bdf83651ee",
          "bff108a3697d64e0"
        ],
        [
          "bfec4ff4c2d2914e",
          "bfd9c6c6f1a93b5c"
        ],
        [
          "c001002622ba74c8",
          "bfe6f8e5457e011c"
        ],
        [
          "3fcc0fac6e2f6830",
          "bfc1bb23a426da40"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_11",
      "startBits": [
        [
          "bff05ee77fe3852a",
          "bfd5bc154d3151c0"
        ],
        [
          "3fefee38e09b0188",
          "bfc2fdb6d53c2ce0"
        ],
        [
          "bff05ada975c42be",
          "bfb7401466fc69a0"
        ],
        [
          "bffb09db0d5ab558",
          "bfecb76626dfed40"
        ]
      ],
      "endBits": [
        [
          "bffd542216b1a388",
          "bff36516039597e7"
        ],
        [
          "3fe762b3c15eda6e",
          "bfd3aa8cc68b790c"
        ],
        [
          "bff28ecf3b21996c",
          "bfd115bca57dab50"
        ],
        [
          "bff86e41a0e03005",
          "bff77920bdcc5589"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 55,
      "weakNodes": 55,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_12",
      "startBits": [
        [
          "bff3393fdfeddac4",
          "3ff29e50bd468c60"
        ],
        [
          "bfe1740c63f916b0",
          "3fef0cd9ff174ca8"
        ],
        [
          "3ff983f4e65793a4",
          "bffeca8d8ebf79a0"
        ],
        [
          "3fd7343c02c57fd8",
          "3fdb73a607d46668"
        ]
      ],
      "endBits": [
        [
          "bffbca7dcb98996f",
          "3fee6be36acac298"
        ],
        [
          "bff7d7f135548a1c",
          "3ff6bfa680505a56"
        ],
        [
          "3ff7fe16c714f8f9",
          "bfefdfe8a9ca719a"
        ],
        [
          "3fa429c34ac1a9c0",
          "bfc7f7e60ee216b0"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_13",
      "startBits": [
        [
          "bff4dacc8ef4d176",
          "bffa6d4dccc9dc3a"
        ],
        [
          "bfff5622822cf8d4",
          "3ffefaf918385804"
        ],
        [
          "3fe545972f7fb2cc",
          "3ffbb4d662f139e2"
        ],
        [
          "bffcbcbde5e390c6",
          "3ffb8e092443d6ac"
        ]
      ],
      "endBits": [
        [
          "bffc93987bba94c4",
          "bff17544421e9f54"
        ],
        [
          "bff9f4bbe587f74f",
          "400624e7c5a0e469"
        ],
        [
          "3fc61f51741b8468",
          "3feb621c84891d34"
        ],
        [
          "bff1332f1236dab0",
          "40057d8deabfce5c"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_14",
      "startBits": [
        [
          "bff5ff8b83438456",
          "bff7333601ca6444"
        ],
        [
          "bff92782016ae0ac",
          "3fee2116d6111880"
        ],
        [
          "bff004b8a112ea0a",
          "3fde4379e999b6c8"
        ],
        [
          "bfe3902f9c378510",
          "3fee9749b970ab64"
        ]
      ],
      "endBits": [
        [
          "bffe0a62b320387d",
          "bffe0b440ea31c69"
        ],
        [
          "c003a17b8bc95713",
          "3ff0fa08a251887f"
        ],
        [
          "bff5b6df29c04709",
          "3fed03ab3b85696a"
        ],
        [
          "bfc3407b4c554478",
          "3ffd711db40075c6"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_15",
      "startBits": [
        [
          "bfefe4599cd9ca24",
          "bfe2ae2944b30a80"
        ],
        [
          "bfb3fc032deebce0",
          "3ff25d6675742f92"
        ],
        [
          "3ff186cb3aafa958",
          "3ffaa028a418f6ae"
        ],
        [
          "bfe3c098d9430634",
          "bfd6cbd80422acb8"
        ]
      ],
      "endBits": [
        [
          "bff4ef53821a88d8",
          "bfd6fe9093096a30"
        ],
        [
          "bfec7c6078cb2dee",
          "3fe2f1c44d615da6"
        ],
        [
          "3ff4864b9a814ea1",
          "3fedd4b98dea727a"
        ],
        [
          "bff1fffd1b6c538e",
          "bfe50f594a3dada2"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_16",
      "startBits": [
        [
          "3fe91b76ce07344c",
          "bff119f70d1010a8"
        ],
        [
          "3fe406c2f547f7d0",
          "3ff3534651b4d0c8"
        ],
        [
          "3fed56fab34d0f24",
          "bf8cf62a62704a00"
        ],
        [
          "3ffe13bead07c5de",
          "3ff5bdb2bf6c245a"
        ]
      ],
      "endBits": [
        [
          "3ff1304a6e0afe21",
          "bfe543630b84f826"
        ],
        [
          "3ff62ecfed4ac945",
          "3ff03ffaa21b5dc2"
        ],
        [
          "3fe7b96bddbb3d44",
          "3fd4de0413165148"
        ],
        [
          "3fed6f9acec4da0c",
          "3fe56d293cc69d18"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 52,
      "weakNodes": 52,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_17",
      "startBits": [
        [
          "3fee10381277b3fc",
          "3fe1a27eaecb1bac"
        ],
        [
          "bfd7f29fdc376fe0",
          "bff1c6127b78b3d8"
        ],
        [
          "bff1bf0cac8ef47e",
          "bff5f52df2360434"
        ],
        [
          "bfcf698b2ca5aeb0",
          "bffe826b152e888c"
        ]
      ],
      "endBits": [
        [
          "3feee4c133c38390",
          "3ff01e52b7bff63f"
        ],
        [
          "bfcacc10b901c320",
          "bfffd9d0c463d85e"
        ],
        [
          "bfe768af38ccf9a0",
          "bfeae52bc6dd9eac"
        ],
        [
          "bfde418d381ab4f8",
          "c006563e887c9cc4"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_18",
      "startBits": [
        [
          "3fa9146d96957d40",
          "bfe82caf1b2e80e0"
        ],
        [
          "bff1205f362753ec",
          "bffc62fc8cfc5d02"
        ],
        [
          "bff5ff5d86dfb082",
          "bfca12c11f91c1f0"
        ],
        [
          "bff22eefa0ef7d5a",
          "3ffc20b4a68a8444"
        ]
      ],
      "endBits": [
        [
          "3fed6b0b9765c150",
          "bff65f79422b09aa"
        ],
        [
          "bfd4eb0243747314",
          "c0005de3310ad78c"
        ],
        [
          "bffa2db79a06254c",
          "bfd1dbbaea73152c"
        ],
        [
          "bff7b4a6c9470e4d",
          "4001675cb63c79c6"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_19",
      "startBits": [
        [
          "3ffcf0ad5ec90a04",
          "bfee164aeb0443d0"
        ],
        [
          "3fa0ae988bf0afc0",
          "bfd5b0920ec66f98"
        ],
        [
          "3f77c5a30bb16200",
          "bfd6ea34bdafac88"
        ],
        [
          "3ff06bc7d9288538",
          "3feb9e2013177b70"
        ]
      ],
      "endBits": [
        [
          "3ff982628e58ad75",
          "bfe98ef471d86e00"
        ],
        [
          "bfdb1c308cd859c8",
          "3fd53acc9eb8c538"
        ],
        [
          "3fe2cd6844be42a6",
          "3fae4073c2f9e0c0"
        ],
        [
          "3fc97870e996bdc0",
          "3ffb61f6710c7019"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 52,
      "weakNodes": 52,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_20",
      "startBits": [
        [
          "bfc2ae1fd6bde900",
          "bff2d63fcd8ea76e"
        ],
        [
          "3ff043471ce13e7e",
          "bfdc7b5810ebee78"
        ],
        [
          "bffd3a26141ba6dc",
          "3fc76f6e511d87c0"
        ],
        [
          "bfd43f5bcc1d7ed0",
          "3ff5807e7141f5ae"
        ]
      ],
      "endBits": [
        [
          "bfe40dbd3cd7c2a2",
          "bfccc78a9fdf5fc8"
        ],
        [
          "3ff3d00fd740cdc2",
          "bfeaac2d4ab0340e"
        ],
        [
          "bffd50ad871f2167",
          "3fdefd40092b00fc"
        ],
        [
          "bfd6b8573a366af0",
          "3ff91379bf776c89"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_21",
      "startBits": [
        [
          "3fd8ed70a8520eb8",
          "bfc5592369b96820"
        ],
        [
          "bff63504635034b8",
          "3fe4258830e818d4"
        ],
        [
          "3fb41719d124f280",
          "bfa4ac527b161240"
        ],
        [
          "3feb7623654689e0",
          "3ffa861b35ed07f4"
        ]
      ],
      "endBits": [
        [
          "bfd4714881d8d2a4",
          "3fe3362e389aead0"
        ],
        [
          "bffc1d8a3a30a240",
          "3fec279fad742bdc"
        ],
        [
          "bfdbf61911fcb280",
          "bfd63aa491a623cc"
        ],
        [
          "3fed146af4d779e8",
          "3ff68cc281aea7c8"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_22",
      "startBits": [
        [
          "bf93e9b3c31a4080",
          "3fb30bee3344df60"
        ],
        [
          "3fed5d1a4b1892b8",
          "3fe33879f45ba5fc"
        ],
        [
          "3ffc997ccf6287d8",
          "3fb73487ca892e40"
        ],
        [
          "3fd0155e05c56fc8",
          "bfe4caaa356a18c8"
        ]
      ],
      "endBits": [
        [
          "3fcb395202e83c68",
          "3fc28376c9472ed8"
        ],
        [
          "3ff99db8ecf4b04d",
          "3ff5bfc1085e9844"
        ],
        [
          "4000401ab2efc1d6",
          "bfe3d082a4f8fc3a"
        ],
        [
          "bfe0a1301fc08e2e",
          "bfe7dbf577e987c6"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_23",
      "startBits": [
        [
          "bff9085d8538ab6c",
          "3ff9652021df2a28"
        ],
        [
          "bfe9edfa1a695b08",
          "bfecf46e5c744b3c"
        ],
        [
          "bfe2801ab3c83dc4",
          "3ffeb8e5cbe9a8d8"
        ],
        [
          "3fc8dd76934eb0e0",
          "3ffb6074100a9d3a"
        ]
      ],
      "endBits": [
        [
          "c00360077b539b66",
          "400405f5926c93ce"
        ],
        [
          "3fa0f3864cc4e780",
          "3fb25d82fb2c5630"
        ],
        [
          "bfe67a306c433618",
          "4005b0297a4cc2db"
        ],
        [
          "3fd10a447ebd5e34",
          "3ffb24874c1edae7"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_24",
      "startBits": [
        [
          "bfaf1c0b8a70f280",
          "3ffaab7be5eb8234"
        ],
        [
          "3fd9544719ae9168",
          "3fe41bbdf3cbec28"
        ],
        [
          "3fd392e0c324f970",
          "bfbacdc562d01ce0"
        ],
        [
          "bffbb4e7183e5b02",
          "3ff097c656b420c2"
        ]
      ],
      "endBits": [
        [
          "3fbd7b6c264604e0",
          "3fe81721494c61da"
        ],
        [
          "3ff5497d700433e8",
          "3ff2605c88ab3923"
        ],
        [
          "3ff374ddff494ea0",
          "bfe956b2a29c8186"
        ],
        [
          "bfee5f679780eeba",
          "3ffd40f5b2464eda"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_25",
      "startBits": [
        [
          "bfe11b5d74efb7c8",
          "3ff6a489475024fe"
        ],
        [
          "3ff6888892751afc",
          "bfdb2cf22993e8b0"
        ],
        [
          "3fd023108807f818",
          "3ffe26d81d4aceae"
        ],
        [
          "3fff5f47c745336a",
          "3fcf7bd54e7c5d80"
        ]
      ],
      "endBits": [
        [
          "bfd0fb9b1c0812c8",
          "3ff7d6efa657a1c7"
        ],
        [
          "400174b698c71618",
          "bfe1f18d776115f8"
        ],
        [
          "bfce29a8f264c448",
          "4005f65876bbf158"
        ],
        [
          "3ff4ab895df8557f",
          "bfdb7edda51c3878"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 51,
      "weakNodes": 51,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_26",
      "startBits": [
        [
          "3fd34b367c02ce30",
          "bff193d75662779c"
        ],
        [
          "3fe51b6efe786468",
          "bff8f14a800d71cc"
        ],
        [
          "3ff5f5c66e0ea6c4",
          "3ff71c3927047452"
        ],
        [
          "bfd1050445d85d68",
          "bfeb21616a9c2c5c"
        ]
      ],
      "endBits": [
        [
          "bfd1f79af2aec514",
          "bff6350e89d80ee8"
        ],
        [
          "3ff05dd1760f3cc9",
          "c00465e70babcdba"
        ],
        [
          "3ffa9bea04d40bf3",
          "3ffb20c1c072790e"
        ],
        [
          "bfbd2425863ba100",
          "bfe0850f2aca0308"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_27",
      "startBits": [
        [
          "3faf96b722ece440",
          "3ff58859153d7cc2"
        ],
        [
          "3fdb4d7169803fe8",
          "3ff9cdd33c4f524a"
        ],
        [
          "3fedf7502e3d37ec",
          "bfd8460918e86790"
        ],
        [
          "3ff9629471a61e7c",
          "3fd835d0a4d48fa0"
        ]
      ],
      "endBits": [
        [
          "3ff008172d1b9e3a",
          "3ff542e65bdd5a39"
        ],
        [
          "3ff4aa234e673537",
          "3ff818e90427eaca"
        ],
        [
          "3fb5184c8384a800",
          "bfd60617e1b2d788"
        ],
        [
          "3fec338e59e39634",
          "3ff07916970cf7ae"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_28",
      "startBits": [
        [
          "bfd929055042f670",
          "bfff60109ae8f18a"
        ],
        [
          "3ff66bb0fa3c3028",
          "bfe9b2575e91acb8"
        ],
        [
          "3ff80483b1586558",
          "3fe192063fd611cc"
        ],
        [
          "3ff290ff291345b2",
          "3fe6905e4f439e64"
        ]
      ],
      "endBits": [
        [
          "bff15304d9f20e5f",
          "c0023e6ee01a6402"
        ],
        [
          "3ffb63a98cd93485",
          "bfee7d9ddaa4addc"
        ],
        [
          "3ff3a5c1ec3c47ea",
          "3fe2bb51fcfd639c"
        ],
        [
          "3fe3815ff19dba9c",
          "bfbbf6c0a4ea7f20"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_29",
      "startBits": [
        [
          "3fe228cb605ce2cc",
          "3ffbbf30e6b50ce8"
        ],
        [
          "bff09e30e36b00f4",
          "3fd27dcd91c0c8d8"
        ],
        [
          "bfeacb0b7ea2bd1c",
          "3ffe5b8c0dbff5fa"
        ],
        [
          "3ff52f5300aa2e86",
          "bfdad1d2f1435438"
        ]
      ],
      "endBits": [
        [
          "3fe6995b30abd7a4",
          "4000a2a40deda3c8"
        ],
        [
          "bfe5d300d8fbdaf4",
          "3fd2a06495a0ea5c"
        ],
        [
          "bfe242fc9cee0d94",
          "40010b9f92953b4e"
        ],
        [
          "3ffe973f1d04a216",
          "bfe1c24ff124e20e"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_30",
      "startBits": [
        [
          "bffd3f4710ac1e96",
          "3fffd0dfa807040e"
        ],
        [
          "3fde1145436c99e8",
          "bfeddab41b6fa6e8"
        ],
        [
          "bff5cdf817f2ad4c",
          "bff5ead899ae85cc"
        ],
        [
          "3fe2fdc82930e954",
          "3ffff3a2e9ca7e4a"
        ]
      ],
      "endBits": [
        [
          "bff8e8b578f912d3",
          "4004655a576bf526"
        ],
        [
          "3ff743b24849c3d5",
          "bff6d813df86c651"
        ],
        [
          "bffa2944eeab0e5f",
          "bff18b49276f5afc"
        ],
        [
          "3fc4e09753624a50",
          "4004be0757fdf86f"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_31",
      "startBits": [
        [
          "3febf6f4b8d1ef30",
          "bfd33e9b1fe38fb0"
        ],
        [
          "bffc8b2035626e22",
          "3fe88faf946682c0"
        ],
        [
          "3ffebf382ef4395a",
          "3ffb6bdfb4fe7c2e"
        ],
        [
          "3fe4378f2b2777a8",
          "bfe8b6d51830bc50"
        ]
      ],
      "endBits": [
        [
          "3feb7253f1bf3a22",
          "bff063e1fc3a1ade"
        ],
        [
          "bff2939be9dea7af",
          "3fe74778b782eda0"
        ],
        [
          "400368c8362b6914",
          "4000f889dcff0d40"
        ],
        [
          "bfc56f07b0a43e70",
          "bfd121153e106cd0"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 49,
      "weakNodes": 49,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_32",
      "startBits": [
        [
          "3fe40b9ca35e7090",
          "bffcd78786b2e064"
        ],
        [
          "3fedf90b8c716eb8",
          "3ff459f6b383e068"
        ],
        [
          "3fc8719a2807a2e0",
          "bffa83fe24690d62"
        ],
        [
          "3ffad85f7230d332",
          "bff498d846d4c56c"
        ]
      ],
      "endBits": [
        [
          "3ff50ba70e58c41f",
          "bffefbc1b4f4f419"
        ],
        [
          "3fe4a657a3536088",
          "3ffa0c55ddd975c1"
        ],
        [
          "bfc921e382589ed0",
          "c0047a5f8ffd6a34"
        ],
        [
          "40035090f90d32ea",
          "bfe621b8b1b4e158"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_33",
      "startBits": [
        [
          "3fe5ae356099ae54",
          "bfd8d771ef754d48"
        ],
        [
          "3fe11376586a67cc",
          "bff61f64aa66b5fc"
        ],
        [
          "3fe83b94562e450c",
          "bff7a1f2a67f0b58"
        ],
        [
          "bfe46154412d6e74",
          "3ffea2cc6c958a86"
        ]
      ],
      "endBits": [
        [
          "3fefa049bcf58e6a",
          "bfc53c8becd53e10"
        ],
        [
          "3fe63a6a882fb564",
          "bff1c13f12a1983c"
        ],
        [
          "3fbcf7ea71d97cb0",
          "c0001ad5caa5fe2b"
        ],
        [
          "bfebb3ab72bf0faa",
          "3ff26ca657590b07"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_34",
      "startBits": [
        [
          "bfff6a7dada20602",
          "3fe83507fbeda038"
        ],
        [
          "3ffb04d604d3d476",
          "3fe7b33d891c1554"
        ],
        [
          "3ffaa8c03539cc5a",
          "bff93b084c09e6aa"
        ],
        [
          "bff5100153128f98",
          "bffbea24da7a568a"
        ]
      ],
      "endBits": [
        [
          "bffea416638a1c0a",
          "3fe3155b0309b15a"
        ],
        [
          "4000c0e7d1d4c5d4",
          "bfa1dc7780cd8be0"
        ],
        [
          "3ff2c085d73a8825",
          "bfe50157a3a462fe"
        ],
        [
          "bff9388af5452a23",
          "bfe7eac071ae1c12"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_35",
      "startBits": [
        [
          "3fe7a9ea5f00e2d8",
          "3ff5f92fb80f95bc"
        ],
        [
          "bff45b05d8912fc8",
          "3ff6df2045404566"
        ],
        [
          "3fe13313b35b8da8",
          "3ffd75268b946da6"
        ],
        [
          "bffcece633062696",
          "3fe29c67f21ade34"
        ]
      ],
      "endBits": [
        [
          "bfcfad465fd5d288",
          "4000d85894fa903a"
        ],
        [
          "bff8a96f1ed23b91",
          "3ffb9b6dd7e1d824"
        ],
        [
          "3ff43ccfc603dcb9",
          "4003b2b6da5c8f70"
        ],
        [
          "bff5ea9a043796b2",
          "3fec8e0d88d8149a"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_36",
      "startBits": [
        [
          "bfdb6ead5fa4bd88",
          "3fc6d3a9bb02dd30"
        ],
        [
          "3ffb2433536b0356",
          "3fe984e8d8305c80"
        ],
        [
          "3ff9f6a684ab2306",
          "bff4ce6f4e2fae0c"
        ],
        [
          "bfeb5dd6e9e6cfe4",
          "3fe924373fae601c"
        ]
      ],
      "endBits": [
        [
          "bfe58c72d1be364c",
          "3fbf12de9645d100"
        ],
        [
          "4001450c000ccc3c",
          "3ff493d9182b9e63"
        ],
        [
          "3ff71deaef9360f6",
          "bfda62a8a95940dc"
        ],
        [
          "bfe0b4ed960ccd7e",
          "3ff99c4b241f49a1"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_37",
      "startBits": [
        [
          "bffb227e85020d7c",
          "3ff93b637f8da98e"
        ],
        [
          "3fe7cb8609dbf8c8",
          "3fefbf2a6456f954"
        ],
        [
          "3ff9031a3f67fb42",
          "bfa1b5f690183140"
        ],
        [
          "bfe7d2bdbc586700",
          "3ff0f04c282ce490"
        ]
      ],
      "endBits": [
        [
          "bff9161ce94c10c2",
          "3ff663120bcfe078"
        ],
        [
          "3ff34d85fe5ccada",
          "3fe13871a1aec92a"
        ],
        [
          "3ff7d1c685b10c06",
          "bfd358a5db7f1188"
        ],
        [
          "bfeb684f5b10bf42",
          "3ffd1609af302ab4"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 56,
      "weakNodes": 56,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_38",
      "startBits": [
        [
          "bff842ea3ad44558",
          "bfcf14068497e230"
        ],
        [
          "bfdb4255f630e8b8",
          "bff2a4caa652e93e"
        ],
        [
          "bff2169a5d492818",
          "bfffdcf79b2370d4"
        ],
        [
          "bff2ce25d453485e",
          "3fe366a43b4041dc"
        ]
      ],
      "endBits": [
        [
          "c002643520f11ee2",
          "bff123c51136fc88"
        ],
        [
          "bfd2e610e6b10b70",
          "bfd59de335815fec"
        ],
        [
          "bfe1f78a8c851d96",
          "c00442a30aab8e94"
        ],
        [
          "bff14b193089ec1f",
          "bfd039278e922654"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_39",
      "startBits": [
        [
          "bff1fb2e5e33795e",
          "3fefefa161ad2790"
        ],
        [
          "bffa7de3819eac96",
          "bff5e5540a6591b2"
        ],
        [
          "bff0ae1a979c5ff8",
          "bffa1162dbf54c9e"
        ],
        [
          "bfefb4f6627589bc",
          "3fee97eec3d3e578"
        ]
      ],
      "endBits": [
        [
          "bfd9cc4df9b27b10",
          "3ff0c27cac0f89f4"
        ],
        [
          "bfeeae4a92d5f162",
          "c0010df4135d02f4"
        ],
        [
          "bff5755e41592e52",
          "bff6460ceb031157"
        ],
        [
          "bff485b7f61c812a",
          "3ff78591ad3eb83e"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 53,
      "weakNodes": 53,
      "orderedNodes": 0,
      "pythonReason": "weak_uncertain_interval"
    },
    {
      "name": "random_40",
      "startBits": [
        [
          "3fe5be27f0335878",
          "bfe440ddd0c35878"
        ],
        [
          "3fe6b6fd16379220",
          "3febb7e02eb115b4"
        ],
        [
          "bff75fffc7912644",
          "bff1de7a37ab2ad8"
        ],
        [
          "3f9bab003b336900",
          "3fd3e41ba69d8638"
        ]
      ],
      "endBits": [
        [
          "3ff3be850c6a5cdb",
          "bfee4b4e539b279a"
        ],
        [
          "3ff23f276ab52205",
          "3fd32fa423f440ac"
        ],
        [
          "bffb3c666bc75ec2",
          "bfffc991ef0671ed"
        ],
        [
          "3fcc3fd3155d09e0",
          "3fe802befd2b4194"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_41",
      "startBits": [
        [
          "3ffcf6a458ae06dc",
          "3ffbc709a549e360"
        ],
        [
          "bfef586a87bac9ac",
          "bffd1c6ba9b537b0"
        ],
        [
          "bfbb9456be177260",
          "bfda30eff0103f90"
        ],
        [
          "bfdb3b320d07ae58",
          "3fe3a75a0cd47d68"
        ]
      ],
      "endBits": [
        [
          "4000e64aac4bd0f5",
          "40044d1fd867ef9e"
        ],
        [
          "bfe87113c3489a06",
          "c0063333e1df8f36"
        ],
        [
          "bfb8b94324ad8910",
          "bfd3aba1453ca7b0"
        ],
        [
          "bff09ce67c39d8d4",
          "3fea744caaab7b30"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_42",
      "startBits": [
        [
          "bff676336e4cbfb2",
          "3ff38e3e959481de"
        ],
        [
          "bfee5583add825d4",
          "3ffd8472b745bc24"
        ],
        [
          "bffb02fbf6f832c4",
          "bffd3250d01a6508"
        ],
        [
          "bfed26fdb201529c",
          "bfdfed7df997f228"
        ]
      ],
      "endBits": [
        [
          "bff03bea5ab13bc3",
          "3fe87780dd633206"
        ],
        [
          "bffd330f7d98c1a5",
          "3ffdb12dee80ea40"
        ],
        [
          "bff24f44a0bcb6ab",
          "c0045619c50a1dc2"
        ],
        [
          "bffe4b0032eef685",
          "bfb54c713eca61a0"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 8,
      "weakNodes": 7,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_43",
      "startBits": [
        [
          "3fe68bf33940f088",
          "3ff92fed561c4c90"
        ],
        [
          "3feebe1232e1b678",
          "bffbbafec3e8721a"
        ],
        [
          "3fe89dac029ceaf8",
          "3ff72cfb38827e1e"
        ],
        [
          "bfb0d2167202f800",
          "bfe33bdce5f0e164"
        ]
      ],
      "endBits": [
        [
          "3fe73a1ea39ff8c0",
          "3ffeadbe7c517065"
        ],
        [
          "3fdb84592a08e0a8",
          "bff3c8535b6a0fcf"
        ],
        [
          "3ff56593ff293fc4",
          "3ff7095d808dd38c"
        ],
        [
          "3facb9da34917c40",
          "bff6e15313cd22a4"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_44",
      "startBits": [
        [
          "3fe5bb8c444b4490",
          "3fefc9eeca75e914"
        ],
        [
          "3fc3049aac386cc0",
          "bfd13226f045a380"
        ],
        [
          "bfe2ebe1b6949550",
          "3fd7721b968f9e38"
        ],
        [
          "bff138f4301f9af8",
          "bfc3df01530135e0"
        ]
      ],
      "endBits": [
        [
          "3fe0c623436858d8",
          "3ffd8c225abe6d45"
        ],
        [
          "3fd8f5282b2ac324",
          "bfdbcc94f6e58c58"
        ],
        [
          "bff0167d4cb4bbc0",
          "bfe34518997fa730"
        ],
        [
          "bff537e2ce87643f",
          "3fdb3f9f2bb3a2c4"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_45",
      "startBits": [
        [
          "3ffdd75920461552",
          "3fca539c2bbb7750"
        ],
        [
          "3ff8aa63967bd56a",
          "bfe91181480e7044"
        ],
        [
          "3ff777351610d836",
          "3fe20a28b88c6628"
        ],
        [
          "3fd69c8a05da6b90",
          "3fe5857eff8d7ffc"
        ]
      ],
      "endBits": [
        [
          "4004ff6629ca942e",
          "bfb32430c8aaa050"
        ],
        [
          "4000a958228f5f9b",
          "bfcf99a6f5564768"
        ],
        [
          "3fe0c18d71bea514",
          "3ff7de4eca163e6f"
        ],
        [
          "3fe8d47cacfb09ec",
          "3feb35713292fdee"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_46",
      "startBits": [
        [
          "3ff70d20db3b40d4",
          "3fef59f8689ecedc"
        ],
        [
          "bfb2b5b8c245e4e0",
          "3ff1b30f2a69daa4"
        ],
        [
          "3fd6655997ebd108",
          "3ff51f335abae03e"
        ],
        [
          "bff36ffb5c2f9764",
          "bfe7a87a0cabf600"
        ]
      ],
      "endBits": [
        [
          "3fe7dc74c258fa56",
          "3fd42b8c4f463fa0"
        ],
        [
          "3fecfe2e7c11e0bc",
          "3ff6160b3a5917b1"
        ],
        [
          "3fda0929d54b6100",
          "3fef7e1d9e6ec96e"
        ],
        [
          "bff02be670be2240",
          "bff06e7baf1bffd2"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_47",
      "startBits": [
        [
          "bfd85b31f4fb2828",
          "bfe97897d65079fc"
        ],
        [
          "bfe0fdbe8a37639c",
          "3fee950632745158"
        ],
        [
          "3fb8cd5cf09ddec0",
          "bfc107d8676e0220"
        ],
        [
          "bffa624bffd32f64",
          "3fddb41a5c5e6920"
        ]
      ],
      "endBits": [
        [
          "bff13cea0bebed09",
          "bff7c62d9b4253d9"
        ],
        [
          "bfc7e7e6be050050",
          "3ffc88633e7dfe82"
        ],
        [
          "bfdb3f2aefa3d508",
          "3feb392b341cee8a"
        ],
        [
          "bfff48bc79ed365c",
          "3fd3c273833d8f98"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_48",
      "startBits": [
        [
          "3ff71a796bad33b6",
          "3ff9e9385b7b0e60"
        ],
        [
          "bffdaf6f1073c748",
          "3ff92a5f7af8e15e"
        ],
        [
          "3fe275ee74c2d46c",
          "3ff49ee62f86382c"
        ],
        [
          "3ff68cc4ca06d760",
          "bfe6c6c4bae10b20"
        ]
      ],
      "endBits": [
        [
          "3ff0037bb8124f62",
          "4004d95f27eae016"
        ],
        [
          "bffdc37878605255",
          "3ff37e95fe04cd23"
        ],
        [
          "3fe09e12ed9af408",
          "3fe1e6183864646a"
        ],
        [
          "3ff2c5a0b1255537",
          "bfbdab7e949efa80"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_49",
      "startBits": [
        [
          "bff02e982cd0bdd6",
          "bff74d576524f616"
        ],
        [
          "3ff51b21450cfc9c",
          "bff543124dbb85ee"
        ],
        [
          "3ffd8e1124f7c2d2",
          "bff9cadc4d265544"
        ],
        [
          "3ffe49545d42f9b4",
          "bfa2862bb7f224c0"
        ]
      ],
      "endBits": [
        [
          "bf90735e277dc3c0",
          "bfe70154947a6cb8"
        ],
        [
          "3ff084c0c869574e",
          "bff8e2dca4c8f229"
        ],
        [
          "4000c28dab0d93d1",
          "c00174ade7b61ea2"
        ],
        [
          "3ff57b7bb1159eb7",
          "bfb3b95a051ca5f0"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_50",
      "startBits": [
        [
          "bfe9102167a20d84",
          "bff5dd5dbb7dd500"
        ],
        [
          "3ff7a097aaed6178",
          "bfe993ad9ec23178"
        ],
        [
          "bfef3df049ad0a28",
          "bffb7f6a3bb6a9f2"
        ],
        [
          "3fd52e8a62812428",
          "3fb44615e55b32a0"
        ]
      ],
      "endBits": [
        [
          "bfd2fa681d861f48",
          "bff1723d7c91ad0b"
        ],
        [
          "40007f3196789182",
          "bffc06663a66acf2"
        ],
        [
          "bfeba2dc4a35551c",
          "bff2269f3fec36f6"
        ],
        [
          "bfa06026ce99fa20",
          "3fd68d2a261b20f4"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_51",
      "startBits": [
        [
          "3fc37267ed9ac540",
          "3ffbb32297cc624c"
        ],
        [
          "3ffc2721bd1f85dc",
          "bff6e4007b950cf2"
        ],
        [
          "3ffe0fbbe6bf3aec",
          "3fd1ce5f34c5c518"
        ],
        [
          "bfd48826de7ec770",
          "bfdb6370b0747d28"
        ]
      ],
      "endBits": [
        [
          "3fe6181351073eca",
          "4005ac05f90d1971"
        ],
        [
          "4003cc4e82cbee20",
          "c0021e15be46d899"
        ],
        [
          "4002bedc63fee976",
          "bfcce46a2b0c0a58"
        ],
        [
          "bfacd1e0419402a0",
          "bfd6baf491abc450"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_52",
      "startBits": [
        [
          "3fd0cab0e78df088",
          "3ffabcf326531f22"
        ],
        [
          "3ffee20173aef328",
          "3ffcf578f6b80276"
        ],
        [
          "3fe5290e0a297768",
          "bfe91e68659dd1ac"
        ],
        [
          "bff628efaf7a9a48",
          "3ff2fca2400b9578"
        ]
      ],
      "endBits": [
        [
          "bfe25f0f49222930",
          "3ffa129ad6c87802"
        ],
        [
          "4004aee794624e80",
          "3ffbf1e179391eff"
        ],
        [
          "3fe98edf48e64752",
          "bff771b4b6853185"
        ],
        [
          "bfeb19b6ea6e85ac",
          "3fe07ade7e273340"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_53",
      "startBits": [
        [
          "bff7d9299ba4e1ae",
          "3ff0b302b3cd60a8"
        ],
        [
          "bfed395d1ffa3780",
          "3fa89d6ff78f4780"
        ],
        [
          "bff3a5f2c056c8ac",
          "3ff666be39335dee"
        ],
        [
          "3ff4d019fe260dea",
          "bffa673cf8ffcbc8"
        ]
      ],
      "endBits": [
        [
          "bff5e06413fb288e",
          "3ff29f30347cd194"
        ],
        [
          "bffa2a2538833c36",
          "3fe144e27301d380"
        ],
        [
          "bfe5a84b42c3affc",
          "4002769a139e6f8a"
        ],
        [
          "3fe05fac6439497e",
          "bffd9510c886a9a0"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_54",
      "startBits": [
        [
          "bffd13836d153da0",
          "bffb5d3649ae19dc"
        ],
        [
          "3ff2d5fbddc896d4",
          "3ffdb374996818c2"
        ],
        [
          "3ff591a5595cd5fa",
          "3ff6a237d5a00964"
        ],
        [
          "bfe4e329a13290e4",
          "3ff1b835c3330374"
        ]
      ],
      "endBits": [
        [
          "bffef3ac6f29a248",
          "bff2a9e8e5741f5a"
        ],
        [
          "3fe2110ca2fc0d1c",
          "3ffc9b3bc5ba625d"
        ],
        [
          "3fe3e5a267db2d98",
          "3ff183057d68fcac"
        ],
        [
          "bff6c4030813953e",
          "3feefd1a17c6d728"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_55",
      "startBits": [
        [
          "bffe7affbf5a33a4",
          "3fffce76f6830a58"
        ],
        [
          "bfee63878f2477b8",
          "3fe2429442218688"
        ],
        [
          "3ff7231ceebcf2c6",
          "3fce55e301596b90"
        ],
        [
          "3fed9466993956a4",
          "3ff9ac86398c90ec"
        ]
      ],
      "endBits": [
        [
          "bffece8cfdc4b254",
          "3ff9ae89d213ebbe"
        ],
        [
          "bffcbf6d08ed9aac",
          "3fee3b2d5994c46e"
        ],
        [
          "3fe0275db56daca8",
          "3ff161df28de3f12"
        ],
        [
          "3fe562a89250b860",
          "3ffcfe2974988353"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_56",
      "startBits": [
        [
          "bff7b6ef716f7152",
          "3fcc14b7545b1b40"
        ],
        [
          "3fdce42683967d90",
          "3ff228ae0e7337d2"
        ],
        [
          "3fed921c042620ac",
          "bff5b8467ee6162c"
        ],
        [
          "bfdfeb9fc20178f8",
          "bfba7dd15e7c7500"
        ]
      ],
      "endBits": [
        [
          "c003c18e81d1b464",
          "3fca4380e8736ac8"
        ],
        [
          "bfc13a97d5e20a90",
          "3ff8b60e016b0cd2"
        ],
        [
          "3fd4ba126d68234c",
          "bff329924a25f1d4"
        ],
        [
          "3fc4cf9e1a835d08",
          "3fd6b8784f619d9c"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_57",
      "startBits": [
        [
          "bff4951dae8962cc",
          "bfe84bdce38e2e94"
        ],
        [
          "3fafe4d915ddb5c0",
          "3feacf2609a86bc0"
        ],
        [
          "bffc31d4abf2dc5c",
          "3fe80fb67f592484"
        ],
        [
          "3f907429f7d13780",
          "3fd6605a912f3100"
        ]
      ],
      "endBits": [
        [
          "bfd4e2d00baed6e0",
          "bff658642f5c37d3"
        ],
        [
          "bfca5a1cfaace440",
          "3fc81fa32ed33660"
        ],
        [
          "c0031886af77f7bc",
          "3ffa7c6cdaf2282b"
        ],
        [
          "bfd5f0062996e0a0",
          "3fd87889dc6cf788"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_58",
      "startBits": [
        [
          "bfec84543fb2786c",
          "bff79e9a1db34420"
        ],
        [
          "3ffa2babc2ad06be",
          "3ff23e45c14d9848"
        ],
        [
          "bfec65786280c0cc",
          "3ff67012df517e68"
        ],
        [
          "bfe175345bbecac4",
          "bff6259c0bad0b58"
        ]
      ],
      "endBits": [
        [
          "bff6fd7b0089b6c6",
          "bff19e6452217723"
        ],
        [
          "3ff3dd1d2fd833cf",
          "3fecfb6e3e36571e"
        ],
        [
          "bfdd6ebd365991c0",
          "4002ee1c393185ce"
        ],
        [
          "bfefccc818b3497e",
          "bfffede678903697"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": false,
      "output": null,
      "nodes": 0,
      "weakNodes": 0,
      "orderedNodes": 0,
      "pythonReason": "initial_contact_ambiguous"
    },
    {
      "name": "random_59",
      "startBits": [
        [
          "3fed81e3a8920578",
          "bfe73c54bd931354"
        ],
        [
          "bfaee075761977c0",
          "bfe1d85fdfbdd0f4"
        ],
        [
          "3ff2b08b3aa4abdc",
          "bff1ef4a22890cc6"
        ],
        [
          "3ff3044df8f45cb4",
          "3ff9a2c3b0f550aa"
        ]
      ],
      "endBits": [
        [
          "3ffeabd4b38bb9da",
          "bff51b533b0f9281"
        ],
        [
          "bfc8f57ac1ccc928",
          "bfaada30361667e0"
        ],
        [
          "3ffb3eea6bc67876",
          "bfed6ac5c000ca40"
        ],
        [
          "400037befc28e36e",
          "3ffb6902607c17aa"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 6,
      "weakNodes": 3,
      "orderedNodes": 3,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_60",
      "startBits": [
        [
          "3fcdcfbc28aa2910",
          "bff307c80fd72bc0"
        ],
        [
          "3fc46e1be4317bd0",
          "bff8a01d40772ffa"
        ],
        [
          "bfef95b8fec22c84",
          "3f933bb0c40f2580"
        ],
        [
          "bff7c108f50eb2e0",
          "3fd1712d28cd6a10"
        ]
      ],
      "endBits": [
        [
          "3ff0f97e154432e6",
          "c0002f3ceaacfd50"
        ],
        [
          "bfc049e0fe0c41f8",
          "bfe750dc172d21e2"
        ],
        [
          "bff113b9458e0f35",
          "bfeb5c26e4723d66"
        ],
        [
          "bff815401fe63867",
          "3fbb44c54fdc5f70"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 8,
      "weakNodes": 7,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_61",
      "startBits": [
        [
          "bff436d02d4fbeda",
          "bfec8a787ddaec54"
        ],
        [
          "3fcb32248823b820",
          "bfda8316cb0b1378"
        ],
        [
          "3fa3f9713bb79bc0",
          "bfbacfc698d26140"
        ],
        [
          "3fea191056111dfc",
          "3ffc9c58f19cc2c0"
        ]
      ],
      "endBits": [
        [
          "bfe291930705dcc4",
          "bfe1ce7b9095ab8a"
        ],
        [
          "bfce97f1f5e64900",
          "bfc8c9a32f6bd958"
        ],
        [
          "3fe609b6016e7532",
          "3fd3560979d696f0"
        ],
        [
          "3fe7d915a30abc2e",
          "400443dfd2f6a464"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 4,
      "weakNodes": 3,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_62",
      "startBits": [
        [
          "bfe2e13e22edbd60",
          "3fdce6c49c95d7b0"
        ],
        [
          "bfeb75c270ae8764",
          "bfedf0c9c1b9c664"
        ],
        [
          "3ffa18d4c1b91606",
          "3fe4e3ed6a668fa4"
        ],
        [
          "bfe7d421470205cc",
          "3ff94342df2c3d02"
        ]
      ],
      "endBits": [
        [
          "bfd40e342bb26a90",
          "bf8deb1e9c94f280"
        ],
        [
          "bffb955b5f9991e9",
          "bff752edd2769a51"
        ],
        [
          "3ff58320af1902e2",
          "3fecf79d8f50ee00"
        ],
        [
          "bfe7249392409c2e",
          "3ff8f284e218a578"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    },
    {
      "name": "random_63",
      "startBits": [
        [
          "bfd6972cfaca9d58",
          "3fff7fc817a88200"
        ],
        [
          "3fff3652b2e7cee0",
          "3ffe30511d79fa2c"
        ],
        [
          "3fd37ce4b3a70e48",
          "3ffa16c4f5881f38"
        ],
        [
          "bffa24a6937008c4",
          "bfb96daecc441c00"
        ]
      ],
      "endBits": [
        [
          "3fdc203a249ae734",
          "40022e7cb7dce774"
        ],
        [
          "3ff388bac782ee6f",
          "3ff5638010c1d678"
        ],
        [
          "bfd39c748d83633c",
          "3ff9d2663cee4643"
        ],
        [
          "bff4d45cba28fbad",
          "bfcb8919d1182e20"
        ]
      ],
      "state": null,
      "generation": 0,
      "initializing": true,
      "maxDepth": 36,
      "maxNodes": 1024,
      "accepted": true,
      "output": {
        "kind": "free",
        "chart": null
      },
      "nodes": 2,
      "weakNodes": 1,
      "orderedNodes": 1,
      "pythonReason": "weak_and_ordered_certified"
    }
  ]
}
"""#
}
