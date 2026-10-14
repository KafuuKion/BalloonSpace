from pathlib import Path

def edit(path,old,new,count=1):
 p=Path(path);s=p.read_text();assert s.count(old)==count,(path,s.count(old),old[:80]);p.write_text(s.replace(old,new))
p='Sources/BalloonWorld2/WorldProductReadings.swift'
edit(p,'    let isActive: Bool\n','    let isActive: Bool\n    var windowEdgeAnchor: WindowEdgeAnchor? = nil\n')
edit(p,'windowBandPoint(index: index, localOffset: offset, at: obstacleTime)','windowBandPoint(index: index, localOffset: offset, at: obstacleTime, anchor: band.windowEdgeAnchor)')
edit(p,'isActive: present && band.isActive)','isActive: present && band.isActive,\n                                               windowEdgeAnchor: band.windowEdgeAnchor.map {\n                                                   WindowEdgeAnchor(edge: WindowEdge(rawValue: $0.edge.rawValue)!, t: $0.t)\n                                               })')
p='Sources/BalloonWorld2/World2FixedScene.swift'
edit(p,'balloonB: nil, windowID: stableID,\n                                                endpointA: point(band.source), endpointB: point(band.target),\n                                                isActive: band.isActive, points: points))','balloonB: nil, windowID: stableID,\n                                                endpointA: point(band.source), endpointB: point(band.target),\n                                                isActive: band.isActive, points: points,\n                                                windowEdgeAnchor: band.windowEdgeAnchor))')
edit(p,'            case let .bindForever(ids):\n                guard connectionTuning != nil','''            case let .connectToWindowEdge(id, windowID, anchor):
                guard connectionTuning != nil, indexByID[id] != nil, !checkedRemovingIDs.contains(id),
                      windowIDs.contains(windowID), anchor.isValid else {
                    throw SceneError.unsupportedCommand("window edge connection needs explicit G parameters, a tracked window and a valid anchor")
                }
            case let .bindForever(ids):
                guard connectionTuning != nil''')
edit(p,'            case let .bindForever(ids):\n                let members = try ids.map','''            case let .connectToWindowEdge(id, windowID, anchor):
                let tuning = connectionTuning!
                let index = nextIndex[id]!
                try candidate.connectToWindowEdge(Self.nozzleAnchor(body: index, asset: nextBodies[index].asset),
                                                  window: nextWindowIDs.firstIndex(of: windowID)!,
                                                  anchor: WorldWindowEdgeAnchor(edge: .init(rawValue: anchor.edge.rawValue)!, t: anchor.t),
                                                  stiffness: tuning.stiffness, dampingRatio: tuning.dampingRatio,
                                                  activationLength: tuning.activationLength,
                                                  stableWindowID: windowID)
            case let .bindForever(ids):
                let members = try ids.map''')
p='Sources/BalloonSpace/WorldPersistence.swift'
edit(p,'        var windowLocalY: Double? = nil','''        var windowLocalY: Double? = nil
        /// New connections retain a fixed edge and ratio; missing fields keep the old absolute offset semantics.
        var windowEdge: WindowEdge? = nil
        var windowEdgeT: Double? = nil''')
edit(p,'                guard let windowID = c.windowID,\n                      let window = windows.first(where: { $0.id == windowID }) else { return nil }','''                guard let windowID = c.windowID else { return nil }
                if let anchor = c.windowEdgeAnchor {
                    guard anchor.isValid else { return nil }
                    return SavedConnection(kind: c.kind.rawValue, indexA: a, indexB: nil,
                                           windowID: windowID, windowEdge: anchor.edge, windowEdgeT: anchor.t)
                }
                guard let window = windows.first(where: { $0.id == windowID }) else { return nil }''')
edit(p,'                guard let id = link.windowID, let window = frame.windows.first(where: { $0.id == id }) else {\n                    throw World2ArchiveError.unsupported("connection window is missing")\n                }','''                guard let id = link.windowID else {
                    throw World2ArchiveError.unsupported("connection window identity is missing")
                }
                if let anchor = link.windowEdgeAnchor {
                    guard anchor.isValid else { throw World2ArchiveError.unsupported("invalid window edge anchor") }
                    connections.append(SavedConnection(kind: link.kind.rawValue, indexA: a, indexB: nil,
                                                       windowID: id, windowEdge: anchor.edge, windowEdgeT: anchor.t))
                    continue
                }
                guard let window = frame.windows.first(where: { $0.id == id }) else {
                    throw World2ArchiveError.unsupported("connection window is missing")
                }''')
edit(p,'                guard let windowID = c.windowID,\n                      windows.contains(where: { $0.id == windowID }),\n                      let x = c.windowLocalX, let y = c.windowLocalY else { return nil }','''                guard let windowID = c.windowID,
                      let window = windows.first(where: { $0.id == windowID }) else { return nil }
                if c.windowEdge != nil || c.windowEdgeT != nil {
                    guard let edge = c.windowEdge, let t = c.windowEdgeT else { return nil }
                    let anchor = WindowEdgeAnchor(edge: edge, t: t)
                    guard anchor.point(in: window.frame) != nil else { return nil }
                    return .connectToWindowEdge(id: ids[c.indexA], windowID: windowID, anchor: anchor)
                }
                guard let x = c.windowLocalX, let y = c.windowLocalY, x.isFinite, y.isFinite else { return nil }''')
