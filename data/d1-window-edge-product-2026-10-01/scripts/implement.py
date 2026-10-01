from pathlib import Path

def edit(path, old, new, count=1):
 p=Path(path);s=p.read_text();assert s.count(old)==count,(path,s.count(old),old[:80]);p.write_text(s.replace(old,new))
Path('Sources/BalloonCore/WindowEdgeAnchor.swift').write_text('''import Foundation

/// The order also defines nearest-edge ties, including rectangle corners.
public enum WindowEdge: String, Codable, CaseIterable, Hashable, Sendable {
    case left, right, bottom, top
}

/// Fixed window edge and normalized position: vertical edges run bottom to top, horizontal edges left to right.
public struct WindowEdgeAnchor: Equatable, Hashable, Codable, Sendable {
    public let edge: WindowEdge
    public let t: Double

    public init(edge: WindowEdge, t: Double) {
        self.edge = edge
        self.t = t
    }

    public var isValid: Bool { t.isFinite && (0...1).contains(t) }

    private static func valid(_ r: BoardRect) -> Bool {
        r.x.isFinite && r.y.isFinite && r.width.isFinite && r.height.isFinite
            && r.width > 0 && r.height > 0 && r.maxX.isFinite && r.maxY.isFinite
    }

    public func point(in r: BoardRect) -> Vector2? {
        guard isValid, Self.valid(r) else { return nil }
        switch edge {
        case .left: return Vector2(x: r.minX, y: r.minY + t * r.height)
        case .right: return Vector2(x: r.maxX, y: r.minY + t * r.height)
        case .bottom: return Vector2(x: r.minX + t * r.width, y: r.minY)
        case .top: return Vector2(x: r.minX + t * r.width, y: r.maxY)
        }
    }

    public static func nearest(to p: Vector2, in r: BoardRect) -> WindowEdgeAnchor? {
        guard p.x.isFinite, p.y.isFinite, valid(r) else { return nil }
        let x = min(max(p.x, r.minX), r.maxX)
        let y = min(max(p.y, r.minY), r.maxY)
        let verticalT = ((y - r.minY) / r.height).clamped(to: 0...1)
        let horizontalT = ((x - r.minX) / r.width).clamped(to: 0...1)
        let candidates: [(WindowEdge, Double, Vector2)] = [
            (.left, verticalT, Vector2(x: r.minX, y: y)),
            (.right, verticalT, Vector2(x: r.maxX, y: y)),
            (.bottom, horizontalT, Vector2(x: x, y: r.minY)),
            (.top, horizontalT, Vector2(x: x, y: r.maxY))
        ]
        var best = candidates[0]
        var distance = hypot(p.x - best.2.x, p.y - best.2.y)
        for candidate in candidates.dropFirst() {
            let next = hypot(p.x - candidate.2.x, p.y - candidate.2.y)
            if next < distance { best = candidate; distance = next }
        }
        return WindowEdgeAnchor(edge: best.0, t: best.1)
    }
}
''')
edit('Sources/BalloonCore/WorldCommand.swift','    case connectToWindow(id: BalloonID, windowID: Int, localPoint: Vector2)','    case connectToWindow(id: BalloonID, windowID: Int, localPoint: Vector2)\n    /// Exact fixed edge and normalized position; the legacy click command retains its offset behavior.\n    case connectToWindowEdge(id: BalloonID, windowID: Int, anchor: WindowEdgeAnchor)')
edit('Sources/BalloonCore/WorldSnapshot.swift','    public var windowID: Int?\n    public var endpointA:', '    public var windowID: Int?\n    public var windowEdgeAnchor: WindowEdgeAnchor?\n    public var endpointA:')
edit('Sources/BalloonCore/WorldSnapshot.swift','                points: [SIMD2<Float>] = []) {','                points: [SIMD2<Float>] = [], windowEdgeAnchor: WindowEdgeAnchor? = nil) {')
edit('Sources/BalloonCore/WorldSnapshot.swift','        self.windowID = windowID\n        self.endpointA', '        self.windowID = windowID\n        self.windowEdgeAnchor = windowEdgeAnchor\n        self.endpointA')
edit('Sources/BalloonCore/Attachments.swift','    public var restLength: Double\n    public var stiffness: Double','    public var restLength: Double\n    public var stiffness: Double\n    public var windowEdgeAnchor: WindowEdgeAnchor? = nil')
edit('Sources/BalloonCore/PhysicsWorld.swift','            connectToWindow(id, windowID: windowID, localPoint: localPoint)','            connectToWindow(id, windowID: windowID, localPoint: localPoint)\n        case let .connectToWindowEdge(id, windowID, anchor):\n            connectToWindowEdge(id, windowID: windowID, anchor: anchor)')
edit('Sources/BalloonCore/PhysicsWorld.swift','    /// 线段与矩形边界的进入点（起点在矩形外时）。','''    private func connectToWindowEdge(_ id: BalloonID, windowID: Int, anchor: WindowEdgeAnchor) {
        guard let a = instance(id), let w = lastObstacles.windows.first(where: { $0.id == windowID }),
              let hit = anchor.point(in: w.frame) else { return }
        let knot = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let offset = Vector2(x: hit.x - w.frame.x, y: hit.y - w.frame.y)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: id, endpoint: .window(id: windowID, localOffset: offset),
                                      restLength: knot.distance(to: hit), stiffness: settings.rubberBandStiffness,
                                      windowEdgeAnchor: anchor))
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: knot, to: hit)
        nextBandID += 1
    }

    /// 线段与矩形边界的进入点（起点在矩形外时）。''')
edit('Sources/BalloonCore/PhysicsWorld.swift','return (pa, Vector2(x: w.frame.x + offset.x, y: w.frame.y + offset.y))','guard let pb = windowBandPoint(band, frame: w.frame, offset: offset) else { return nil }\n            return (pa, pb)')
edit('Sources/BalloonCore/PhysicsWorld.swift','    /// 某根橡皮筋的珠子链中间点，供快照带给渲染层。','''    private func windowBandPoint(_ band: RubberBand, frame: BoardRect, offset: Vector2) -> Vector2? {
        if let anchor = band.windowEdgeAnchor { return anchor.point(in: frame) }
        return Vector2(x: frame.x + offset.x, y: frame.y + offset.y)
    }

    /// 某根橡皮筋的珠子链中间点，供快照带给渲染层。''')
edit('Sources/BalloonCore/PhysicsWorld.swift','let p = Vector2(x: w.frame.x + offset.x, y: w.frame.y + offset.y)','guard let p = windowBandPoint(band, frame: w.frame, offset: offset) else { continue }')
edit('Sources/BalloonCore/PhysicsWorld.swift','let pb = w.map { Vector2(x: $0.frame.x + offset.x, y: $0.frame.y + offset.y) } ?? pa','let pb = w.flatMap { windowBandPoint(band, frame: $0.frame, offset: offset) } ?? pa')
edit('Sources/BalloonCore/PhysicsWorld.swift','isActive: w != nil, points: w != nil ? ropePoints(band) : []))','isActive: w != nil, points: w != nil ? ropePoints(band) : [],\n                                                windowEdgeAnchor: band.windowEdgeAnchor))')
# Keep the Core dependency at the product adapter boundary.
p='Sources/BalloonWorld2/World.swift'
edit(p,'enum WorldBandEndpoint: Equatable {','''struct WorldWindowEdgeAnchor: Equatable {
    enum Edge: String { case left, right, bottom, top }
    let edge: Edge
    let t: Double
    var isValid: Bool { t.isFinite && (0...1).contains(t) }
    func point(in r: WindowRectangle) -> Vec2? {
        guard isValid, r.left.isFinite, r.right.isFinite, r.bottom.isFinite, r.top.isFinite,
              r.right > r.left, r.top > r.bottom,
              (r.right - r.left).isFinite, (r.top - r.bottom).isFinite else { return nil }
        switch edge {
        case .left: return Vec2(x: r.left, y: r.bottom + t * (r.top - r.bottom))
        case .right: return Vec2(x: r.right, y: r.bottom + t * (r.top - r.bottom))
        case .bottom: return Vec2(x: r.left + t * (r.right - r.left), y: r.bottom)
        case .top: return Vec2(x: r.left + t * (r.right - r.left), y: r.top)
        }
    }
}

enum WorldBandEndpoint: Equatable {''')
edit(p,'    var lastVisibleEndpoint: Vec2? = nil','    var lastVisibleEndpoint: Vec2? = nil\n    var windowEdgeAnchor: WorldWindowEdgeAnchor? = nil')
edit(p,'lastVisibleEndpoint: band.lastVisibleEndpoint)','lastVisibleEndpoint: band.lastVisibleEndpoint,\n                                   windowEdgeAnchor: band.windowEdgeAnchor)')
edit(p,'trial.windowBandPoint(index: window, localOffset: offset, at: t1)','trial.windowBandPoint(index: window, localOffset: offset, at: t1, anchor: trial.connections.bands[index].windowEdgeAnchor)')
edit(p,'windowBandPoint(index: index, localOffset: offset, at: time)','windowBandPoint(index: index, localOffset: offset, at: time, anchor: band.windowEdgeAnchor)')
edit(p,'func windowBandPoint(index: Int, localOffset: Vec2, at time: Double) -> Vec2 {\n        let rectangle = configuration.windows[index].rectangle(at: time)\n        return Vec2(x: rectangle.left + localOffset.x, y: rectangle.bottom + localOffset.y)\n    }','''func windowBandPoint(index: Int, localOffset: Vec2, at time: Double, anchor: WorldWindowEdgeAnchor? = nil) -> Vec2 {
        let rectangle = configuration.windows[index].rectangle(at: time)
        return windowBandPoint(rectangle: rectangle, localOffset: localOffset, anchor: anchor)
    }

    func windowBandPoint(rectangle: WindowRectangle, localOffset: Vec2, anchor: WorldWindowEdgeAnchor?) -> Vec2 {
        if let anchor, let point = anchor.point(in: rectangle) { return point }
        return Vec2(x: rectangle.left + localOffset.x, y: rectangle.bottom + localOffset.y)
    }''')
edit(p,'    /// I2a will call this when a window leaves or re-enters the tracking snapshot. The band remains in the table.','''    /// Uses the requested edge directly, even when the knot is inside the window.
    @discardableResult
    mutating func connectToWindowEdge(_ a: WorldNozzleAnchor, window: Int, anchor: WorldWindowEdgeAnchor,
                                      stiffness: Double, dampingRatio: Double, activationLength: Double,
                                      stableWindowID: Int? = nil) throws -> Int {
        guard validNozzleAnchor(a), configuration.windows.indices.contains(window),
              stiffness > 0, stiffness.isFinite, dampingRatio >= 0, dampingRatio.isFinite,
              activationLength > 0, activationLength.isFinite,
              let hit = anchor.point(in: configuration.windows[window].rectangle(at: time)) else {
            throw WorldInputError.invalidConnection
        }
        let rectangle = configuration.windows[window].rectangle(at: time)
        let knot = nozzlePosition(a, positions: bodies.map(\\.kernel.state.positions))
        let before = connectionPotential()
        let id = connections.nextBandID
        connections.nextBandID += 1
        connections.bands.append(WorldRubberBand(id: id, source: a,
                                                endpoint: .window(index: window, localOffset: hit - Vec2(x: rectangle.left, y: rectangle.bottom)),
                                                restLength: (knot - hit).length, stiffness: stiffness,
                                                dampingRatio: dampingRatio, activationLength: activationLength,
                                                isActive: true, stableWindowID: stableWindowID,
                                                lastVisibleEndpoint: hit, windowEdgeAnchor: anchor))
        connections.pendingSwitchEnergy += connectionPotential() - before
        requestSleepWake()
        return id
    }

    /// I2a will call this when a window leaves or re-enters the tracking snapshot. The band remains in the table.''')
edit(p,'windowBandPoint(index: window, localOffset: offset, at: time)','windowBandPoint(index: window, localOffset: offset, at: time, anchor: band.windowEdgeAnchor)')
edit(p,'return (terms, Vec2(x: rectangle.left + localOffset.x, y: rectangle.bottom + localOffset.y))','return (terms, windowBandPoint(rectangle: rectangle, localOffset: localOffset, anchor: band.windowEdgeAnchor))')
edit(p,'if case .window(let index, _) = band.endpoint {\n                let old = w0','if case .window(let index, let offset) = band.endpoint {\n                let old = w0')
edit(p,'let delta = Vec2(x: new.left - old.left, y: new.bottom - old.bottom)',"""let delta: Vec2
                if let anchor = band.windowEdgeAnchor {
                    delta = windowBandPoint(rectangle: new, localOffset: offset, anchor: anchor)
                        - windowBandPoint(rectangle: old, localOffset: offset, anchor: anchor)
                } else {
                    delta = Vec2(x: new.left - old.left, y: new.bottom - old.bottom)
                }""")
