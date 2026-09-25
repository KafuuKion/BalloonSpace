import Foundation

// P3-D2a registration dump: partition, laws and event table per shape as JSON (for the region figures and LF0).

@main
struct LFDumpMain {
    static func main() throws {
        let args = CommandLine.arguments
        let assets = URL(fileURLWithPath: args[1])
        let out = URL(fileURLWithPath: args[2])
        var params = P3LFParameters()
        if args.count > 3, let v = Double(args[3]) { params.neckStandardStretch = v }
        if let v = ProcessInfo.processInfo.environment["LF_POWER"].flatMap(Double.init) { params.powerWeight = v }
        if let v = ProcessInfo.processInfo.environment["LF_COVER"].flatMap(Double.init) { params.coverageFactor = v }
        if let v = ProcessInfo.processInfo.environment["LF_MEDIAL"].flatMap(Double.init) { params.medialRatio = v }
        if let v = ProcessInfo.processInfo.environment["LF_REACH"].flatMap(Double.init) { params.medialReach = v }
        var all: [[String: Any]] = []
        for shape in LFAssets.shapes {
            let mesh = try LFAssets.load(assets, shape)
            let part = try P3LFPartition.make(mesh: mesh, parameters: params)
            let map = try P3LocalFillMap(partition: part, setting: P3LFSetting(.baseline), parameters: params)
            var regions: [[String: Any]] = []
            for k in 0..<part.regionCount {
                let law = map.laws[k]
                regions.append(["index": k, "neck": part.isNeck[k], "vertices": part.regionVertices[k].count,
                                "triangles": part.regionTriangles[k].count, "width": part.widthStd[k],
                                "centroid": [part.centroid[k].x, part.centroid[k].y], "adjacent": part.adjacency[k],
                                "areaStd": law.area.area(at: 0.5), "mu": map.mu[k], "fPeak": law.fPeak, "fValley": law.fValley,
                                "lam1": law.lam1, "lamStd": law.lamStd])
            }
            let ev = ProcessInfo.processInfo.environment["LF_EVENTS"] == nil ? [] : map.eventTable()
            var eventsBySetting: [String: Any] = [:]
            if ProcessInfo.processInfo.environment["LF_EVENTS"] != nil {
                for s in P3LFSaturation.allCases {
                    let m = try P3LocalFillMap(partition: part, setting: P3LFSetting(s), parameters: params)
                    eventsBySetting[s.rawValue] = m.eventTable().map { ["region": $0.region, "t": $0.time.isFinite ? $0.time : -1, "F": $0.globalFill,
                                                                        "tLambdaFill": $0.timeLambdaFill ?? -1] }
                    eventsBySetting[s.rawValue + "-mu"] = m.mu
                    eventsBySetting[s.rawValue + "-beta"] = m.beta
                    eventsBySetting[s.rawValue + "-nu"] = m.narrowness
                    eventsBySetting[s.rawValue + "-peak"] = m.laws.map(\.peakPressure)
                }
            }
            let pos = mesh.normal.map { [$0.x, $0.y] }
            all.append(["shape": shape, "K": part.regionCount, "neckRegion": part.neckRegion as Any, "neckRule": part.neckRule,
                        "labels": part.labels, "triangles": mesh.triangles, "positions": pos, "regions": regions,
                        "dHalf": map.dHalf, "neckStdGeo": map.neckStandardStretchGeometric as Any, "eventTables": eventsBySetting,
                        "events": ev.map { ["region": $0.region, "t": $0.time.isFinite ? $0.time : -1, "F": $0.globalFill, "tLambdaFill": $0.timeLambdaFill ?? -1] }])
            print(shape, "K", part.regionCount, "neck", part.neckRegion ?? -1, "dHalf", map.dHalf, "neckGeo", map.neckStandardStretchGeometric ?? 0,
                  "events", ev.map { "\($0.region)@\(String(format: "%.2f", $0.time))" }.joined(separator: " "))
        }
        let data = try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys])
        try data.write(to: out)
    }
}
