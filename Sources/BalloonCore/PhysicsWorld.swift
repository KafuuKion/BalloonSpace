import Foundation

public struct WindowObstacle: Equatable, Sendable {
    public var id: Int
    public var frame: BoardRect
    public var velocity: Vector2

    public init(id: Int, frame: BoardRect, velocity: Vector2 = .zero) {
        self.id = id
        self.frame = frame
        self.velocity = velocity
    }
}

public struct BalloonState: Equatable, Sendable {
    public var center: Vector2
    public var velocity: Vector2
    public var radius: Double
    public var squeeze: Double
    public var isBehindWindows: Bool
    public var blockerIDs: Set<Int>

    public init(
        center: Vector2,
        velocity: Vector2,
        radius: Double = 58,
        squeeze: Double = 0,
        isBehindWindows: Bool = false,
        blockerIDs: Set<Int> = []
    ) {
        self.center = center
        self.velocity = velocity
        self.radius = radius
        self.squeeze = squeeze
        self.isBehindWindows = isBehindWindows
        self.blockerIDs = blockerIDs
    }
}

public final class PhysicsWorld {
    public var bounds: BoardRect
    public private(set) var balloon: BalloonState

    public init(bounds: BoardRect, balloon: BalloonState) {
        self.bounds = bounds
        self.balloon = balloon
    }

    public func reset(center: Vector2? = nil) {
        let fallback = Vector2(x: bounds.center.x, y: bounds.center.y + bounds.height * 0.15)
        balloon = BalloonState(
            center: center ?? fallback,
            velocity: Vector2(x: 145, y: 95),
            radius: balloon.radius
        )
    }

    public func step(deltaTime rawDeltaTime: Double, obstacles: [WindowObstacle]) {
        let dt = rawDeltaTime.clamped(to: 1.0 / 240.0 ... 1.0 / 30.0)
        balloon.squeeze *= pow(0.08, dt)

        if balloon.isBehindWindows {
            updateRetreatState(obstacles: obstacles)
        }

        balloon.velocity.y += 7 * dt
        balloon.velocity = balloon.velocity * pow(0.985, dt)
        balloon.center = balloon.center + balloon.velocity * dt
        resolveBoardEdges()

        guard !balloon.isBehindWindows else { return }

        var contacts: [(obstacle: WindowObstacle, normal: Vector2, penetration: Double)] = []
        for obstacle in obstacles {
            if let contact = circleContact(with: obstacle.frame) {
                contacts.append((obstacle, contact.normal, contact.penetration))
            }
        }

        let opposedContacts = contacts.contains { first in
            contacts.contains { second in
                first.obstacle.id != second.obstacle.id && first.normal.dot(second.normal) < -0.55
            }
        }
        let severeContact = contacts.contains { $0.penetration > balloon.radius * 0.58 }

        if (opposedContacts || severeContact), !contacts.isEmpty {
            balloon.isBehindWindows = true
            balloon.blockerIDs = Set(contacts.map(\.obstacle.id))
            balloon.squeeze = max(balloon.squeeze, 0.9)
            balloon.velocity = balloon.velocity * 0.55
            return
        }

        for contact in contacts.sorted(by: { $0.penetration > $1.penetration }) {
            resolve(contact: contact)
        }
    }

    private func resolveBoardEdges() {
        let radius = balloon.radius
        let restitution = 0.82

        if balloon.center.x - radius < bounds.minX {
            balloon.center.x = bounds.minX + radius
            balloon.velocity.x = abs(balloon.velocity.x) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        } else if balloon.center.x + radius > bounds.maxX {
            balloon.center.x = bounds.maxX - radius
            balloon.velocity.x = -abs(balloon.velocity.x) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        }

        if balloon.center.y - radius < bounds.minY {
            balloon.center.y = bounds.minY + radius
            balloon.velocity.y = abs(balloon.velocity.y) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        } else if balloon.center.y + radius > bounds.maxY {
            balloon.center.y = bounds.maxY - radius
            balloon.velocity.y = -abs(balloon.velocity.y) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        }
    }

    private func circleContact(with rect: BoardRect) -> (normal: Vector2, penetration: Double)? {
        let nearest = Vector2(
            x: balloon.center.x.clamped(to: rect.minX ... rect.maxX),
            y: balloon.center.y.clamped(to: rect.minY ... rect.maxY)
        )
        let offset = balloon.center - nearest
        let distance = offset.length

        if distance > 0.000_001 {
            let penetration = balloon.radius - distance
            guard penetration > 0 else { return nil }
            return (offset / distance, penetration)
        }

        guard rect.contains(balloon.center) else { return nil }
        let candidates: [(Vector2, Double)] = [
            (Vector2(x: -1, y: 0), balloon.center.x - rect.minX),
            (Vector2(x: 1, y: 0), rect.maxX - balloon.center.x),
            (Vector2(x: 0, y: -1), balloon.center.y - rect.minY),
            (Vector2(x: 0, y: 1), rect.maxY - balloon.center.y)
        ]
        let nearestEdge = candidates.min(by: { $0.1 < $1.1 })!
        return (nearestEdge.0, balloon.radius + nearestEdge.1)
    }

    private func resolve(contact: (obstacle: WindowObstacle, normal: Vector2, penetration: Double)) {
        balloon.center = balloon.center + contact.normal * (contact.penetration + 0.5)
        let relativeVelocity = balloon.velocity - contact.obstacle.velocity
        let closingSpeed = relativeVelocity.dot(contact.normal)
        if closingSpeed < 0 {
            balloon.velocity = balloon.velocity - contact.normal * (1.72 * closingSpeed)
            balloon.velocity = balloon.velocity + contact.obstacle.velocity * 0.18
        }
        balloon.squeeze = max(balloon.squeeze, (contact.penetration / balloon.radius).clamped(to: 0 ... 1))
    }

    private func updateRetreatState(obstacles: [WindowObstacle]) {
        let blockers = obstacles.filter { balloon.blockerIDs.contains($0.id) }
        let stillBlocked = blockers.contains { obstacle in
            obstacle.frame.expanded(by: balloon.radius + 18).contains(balloon.center)
        }

        if blockers.isEmpty || !stillBlocked {
            balloon.isBehindWindows = false
            balloon.blockerIDs.removeAll()
            balloon.velocity = balloon.velocity + Vector2(x: 35, y: 25)
        }
    }
}
