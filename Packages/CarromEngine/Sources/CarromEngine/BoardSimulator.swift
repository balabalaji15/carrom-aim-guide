import Foundation

/// A moving piece in the interactive 2D carrom simulation.
public struct SimulatedPiece: Equatable, Sendable {
    public var piece: CarromPiece
    public var velocity: Vec2

    public init(piece: CarromPiece, velocity: Vec2 = .zero) {
        self.piece = piece
        self.velocity = velocity
    }

    public var mass: Double {
        piece.kind == .striker ? 1.55 : 1.0
    }
}

/// Result of advancing a simulation frame.
public struct SimulationStepResult: Equatable, Sendable {
    public var pieces: [SimulatedPiece]
    public var pottedCoins: [CarromPiece]
    public var strikerPotted: Bool
    public var isMoving: Bool

    public init(pieces: [SimulatedPiece], pottedCoins: [CarromPiece], strikerPotted: Bool, isMoving: Bool) {
        self.pieces = pieces
        self.pottedCoins = pottedCoins
        self.strikerPotted = strikerPotted
        self.isMoving = isMoving
    }
}

/// Pure, deterministic 2D rigid-disc physics engine for the playable Demo Board (and practice shots).
public enum BoardSimulator {

    /// Maximum striker launch speed in board units per second (at 100% power).
    public static let maxLaunchSpeed: Double = 1480.0
    /// Minimum striker launch speed in board units per second (at 0% power).
    public static let minLaunchSpeed: Double = 360.0
    /// Exponential speed decay factor per second on the powdered board surface.
    public static let frictionPerSecond: Double = 1.65
    /// Linear deceleration so rolling pieces stop cleanly without drifting forever.
    public static let linearDrag: Double = 62.0
    /// Cushion bounce energy retention.
    public static let cushionRestitution: Double = 0.78
    /// Disc-to-disc collision energy retention.
    public static let pieceRestitution: Double = 0.90
    /// Below this speed (board units/s) a piece is considered stopped.
    public static let stopSpeedThreshold: Double = 12.0

    /// Launches the striker along `aimAngle` with normalized `power` in `0...1`.
    public static func initialState(
        pieces: [CarromPiece],
        aimAngle: Double,
        power: Double
    ) -> [SimulatedPiece] {
        let clampedPower = GeometryMath.clamp(power.isFinite ? power : 0.7, 0.1, 1.0)
        let speed = minLaunchSpeed + (maxLaunchSpeed - minLaunchSpeed) * clampedPower
        let launchVelocity = Vec2(cos(aimAngle), sin(aimAngle)) * speed
        return pieces.map { piece in
            SimulatedPiece(
                piece: piece,
                velocity: piece.kind == .striker ? launchVelocity : .zero
            )
        }
    }

    /// Advances the simulation by `dt` seconds using sub-stepping for crisp, tunnel-free collisions.
    public static func step(
        state: [SimulatedPiece],
        dt: Double,
        pockets: [Pocket],
        boardSize: Double = BoardMetrics.size
    ) -> SimulationStepResult {
        let clampedDt = max(0, min(0.05, dt))
        let subSteps = 6
        let h = clampedDt / Double(subSteps)

        var bodies = state
        var pottedCoins: [CarromPiece] = []
        var strikerPotted = false

        for _ in 0..<subSteps {
            // 1. Integrate positions.
            for i in bodies.indices {
                bodies[i].piece.position = bodies[i].piece.position + bodies[i].velocity * h
            }

            // 2. Check pocket captures before cushion bounces so corner shots drop naturally.
            var remaining: [SimulatedPiece] = []
            remaining.reserveCapacity(bodies.count)
            for body in bodies {
                let captured = pockets.contains { pocket in
                    pocket.radius > 0 && body.piece.position.distance(to: pocket.center) <= pocket.radius * 0.98
                }
                if captured {
                    if body.piece.kind == .striker {
                        strikerPotted = true
                    } else {
                        pottedCoins.append(body.piece)
                    }
                } else {
                    remaining.append(body)
                }
            }
            bodies = remaining

            // 3. Cushion collisions.
            for i in bodies.indices {
                let r = bodies[i].piece.radius
                var pos = bodies[i].piece.position
                var vel = bodies[i].velocity
                let lower = r
                let upper = boardSize - r

                if pos.x < lower {
                    pos.x = lower
                    if vel.x < 0 { vel.x = -vel.x * cushionRestitution }
                } else if pos.x > upper {
                    pos.x = upper
                    if vel.x > 0 { vel.x = -vel.x * cushionRestitution }
                }

                if pos.y < lower {
                    pos.y = lower
                    if vel.y < 0 { vel.y = -vel.y * cushionRestitution }
                } else if pos.y > upper {
                    pos.y = upper
                    if vel.y > 0 { vel.y = -vel.y * cushionRestitution }
                }

                bodies[i].piece.position = pos
                bodies[i].velocity = vel
            }

            // 4. Pairwise elastic disc collisions.
            let count = bodies.count
            if count >= 2 {
                for i in 0..<(count - 1) {
                    for j in (i + 1)..<count {
                        let delta = bodies[j].piece.position - bodies[i].piece.position
                        let minDist = bodies[i].piece.radius + bodies[j].piece.radius
                        let distSq = delta.lengthSquared
                        guard distSq < minDist * minDist, distSq > 1e-10 else { continue }

                        let dist = distSq.squareRoot()
                        let normal = delta / dist
                        let overlap = minDist - dist

                        let invMassI = 1.0 / bodies[i].mass
                        let invMassJ = 1.0 / bodies[j].mass
                        let invMassSum = invMassI + invMassJ

                        // Separate overlapping discs proportionally to inverse mass.
                        let correction = normal * (overlap / invMassSum)
                        bodies[i].piece.position = bodies[i].piece.position - correction * invMassI
                        bodies[j].piece.position = bodies[j].piece.position + correction * invMassJ

                        let relVel = bodies[j].velocity - bodies[i].velocity
                        let velAlongNormal = relVel.dot(normal)
                        guard velAlongNormal < 0 else { continue }

                        let impulseMag = -(1.0 + pieceRestitution) * velAlongNormal / invMassSum
                        let impulse = normal * impulseMag
                        bodies[i].velocity = bodies[i].velocity - impulse * invMassI
                        bodies[j].velocity = bodies[j].velocity + impulse * invMassJ
                    }
                }
            }

            // 5. Friction damping.
            let expFactor = exp(-frictionPerSecond * h)
            for i in bodies.indices {
                let speed = bodies[i].velocity.length
                if speed <= stopSpeedThreshold {
                    bodies[i].velocity = .zero
                } else {
                    let nextSpeed = max(0, speed * expFactor - linearDrag * h)
                    bodies[i].velocity = nextSpeed <= stopSpeedThreshold
                        ? .zero
                        : bodies[i].velocity * (nextSpeed / speed)
                }
            }
        }

        let isMoving = bodies.contains { $0.velocity.length > stopSpeedThreshold }
        return SimulationStepResult(
            pieces: bodies,
            pottedCoins: pottedCoins,
            strikerPotted: strikerPotted,
            isMoving: isMoving
        )
    }
}
