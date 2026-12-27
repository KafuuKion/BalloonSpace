import Foundation
import BalloonCore
import BalloonMeshKit

/// Coordinate preparation only. Neither this value nor its nozzle suggestion is a mesh,
/// a recognized neck, a certification result or registration eligibility.
struct CustomShapeGeometryInput: Equatable, Sendable {
    enum Stage: String, Sendable { case coordinatesPrepared }

    struct NozzleSuggestion: Equatable, Codable, Sendable {
        /// Meters, relative to the source body's bounds center; x right, y up.
        let base: Vector2
        /// Unit vector, x right, y up. Connectivity and outwardness are not certified here.
        let direction: Vector2
    }

    enum Selection: Equatable, Codable, Sendable {
        /// The Reader's position/direction suggestion, not a generated standard neck.
        case automaticStandard(suggestion: NozzleSuggestion)
        /// The saved user point and direction, converted without snapping to the boundary.
        case nozzle(request: NozzleSuggestion)
        /// Converted user polygon, without simple-polygon or neck recognition assertions.
        case preserveSVGNeck(region: [Vector2])
    }

    enum AutomaticAnchorPolicy: String, Codable, Sendable {
        case holePreservingOuterSupportV2 = "hole-preserving-outer-support-v2"
        case clockwiseSupport = "clockwise-svg-outer-support-v2"
        case counterClockwiseSupport = "counterclockwise-svg-outer-support-v2"
    }

    struct ConversionRecipe: Equatable, Codable, Sendable {
        /// Root's 2026-10-01 implementation decision, not a newly asserted user decision.
        let sizePolicyRevision: String
        var automaticAnchorPolicy: AutomaticAnchorPolicy? = nil
        let frame: CustomShapePreviewFrame
        /// Resolved SVG user coordinates, x right, y down; body outer loop only.
        let bodyBoundsSVG: BoardRect
        let originSVG: Vector2
        let metersPerSVGUnit: Double
        /// Reader outer area minus its holes, before neck replacement or insertion.
        let netMaterialAreaSVG: Double
        let targetNetMaterialAreaSquareMeters: Double
        /// Recorded only; this preparation does not stretch the neck or any geometry.
        let neckLengthMultiplier: Double
    }

    static let sizePolicyRevision = "custom-svg-net-area-12in-body-bounds-center-v1-root-2026-10-01"
    static let targetNetMaterialAreaSquareMeters = Double.pi * 0.1524 * 0.1524

    let id: CustomShapeID
    let sourceSVG: Data
    let sourceSHA256: String
    let requestedOptions: CustomShapeImportOptions
    let conversionRecipe: ConversionRecipe
    let outer: [Vector2]
    let holes: [[Vector2]]
    let selection: Selection
    var stage: Stage { .coordinatesPrepared }

    /// Reparse the exact saved source. No files are written and no asset is generated.
    static func prepare(id: CustomShapeID, sourceSVG: Data, expectedSourceSHA256: String,
                        options: CustomShapeImportOptions,
                        automaticAnchorPolicy: AutomaticAnchorPolicy? = nil) throws -> Self {
        let sourceHash = CustomShapeDigest.sha256(sourceSVG)
        guard sourceHash == expectedSourceSHA256 else { throw PreparationError.sourceHashMismatch }
        // Decoded options do not pass through their validating initializer.
        try options.validate()
        let parsed = try SVGOutlineReader.read(data: sourceSVG)
        let preview = parsed.preview
        let frame = CustomShapePreviewFrame(basis: preview.basis == .svgViewBox ? .svgViewBox : .resolvedDrawingBounds,
                                            minX: preview.frame.minX, minY: preview.frame.minY,
                                            width: preview.frame.width, height: preview.frame.height)
        try frame.validate()
        if let saved = options.previewFrame {
            guard saved == frame else { throw PreparationError.frameMismatch }
        } else if case .automaticStandard = options.neckSelection {
            // An automatic draft may acquire this parse's frame without changing its request.
        } else {
            throw PreparationError.frameMismatch
        }

        // A Bézier or line may return to the start before Z. Polygon operations
        // close loops implicitly, so retaining this point adds a zero-length edge.
        func implicitClosure(_ loop: [Vector2]) -> [Vector2] {
            guard loop.count > 1, loop.first == loop.last else { return loop }
            return Array(loop.dropLast())
        }
        let sourceOuter = implicitClosure(preview.outer)
        let sourceHoles = preview.holes.map(implicitClosure)
        guard sourceOuter.count >= 3, sourceOuter.allSatisfy(finite),
              sourceHoles.allSatisfy({ $0.count >= 3 && $0.allSatisfy(finite) }) else {
            throw PreparationError.invalidGeometry("Invalid finite body loops")
        }
        // These bounds intentionally exclude viewBox whitespace, decoration and hole bounds.
        let minX = sourceOuter.map(\.x).min()!
        let minY = sourceOuter.map(\.y).min()!
        let maxX = sourceOuter.map(\.x).max()!
        let maxY = sourceOuter.map(\.y).max()!
        let width = maxX - minX
        let height = maxY - minY
        let origin = Vector2(x: minX + width / 2, y: minY + height / 2)
        guard width.isFinite, height.isFinite, width > 0, height > 0, finite(origin) else {
            throw PreparationError.invalidGeometry("Body bounds overflow or are degenerate")
        }
        let area = parsed.outline.bodyAreaPx
        guard area.isFinite, area > 0 else { throw PreparationError.invalidGeometry("Net source area must be positive") }
        let scaleSquared = targetNetMaterialAreaSquareMeters / area
        let scale = scaleSquared.squareRoot()
        guard scaleSquared.isFinite, scaleSquared > 0, scale.isFinite, scale > 0 else {
            throw PreparationError.invalidGeometry("SVG-to-meter scale overflow or underflow")
        }

        func meters(_ p: Vector2) throws -> Vector2 {
            guard finite(p) else { throw PreparationError.invalidGeometry("Non-finite SVG point") }
            let x = p.x - origin.x
            let y = p.y - origin.y
            let result = Vector2(x: x * scale, y: -y * scale)
            guard x.isFinite, y.isFinite, finite(result) else {
                throw PreparationError.invalidGeometry("SVG-to-meter point overflow")
            }
            return result
        }
        func selectedPoint(_ p: CustomShapePoint) throws -> Vector2 {
            guard p.isValid else { throw PreparationError.invalidGeometry("Invalid normalized selection point") }
            let xOffset = frame.width * p.x
            let yOffset = frame.height * p.y
            let pSVG = Vector2(x: frame.minX + xOffset, y: frame.minY + yOffset)
            guard xOffset.isFinite, yOffset.isFinite, finite(pSVG) else {
                throw PreparationError.invalidGeometry("Selection frame conversion overflow")
            }
            return try meters(pSVG)
        }
        func unitDirection(x: Double, y: Double) throws -> Vector2 {
            guard x.isFinite, y.isFinite else { throw PreparationError.invalidGeometry("Direction conversion overflow") }
            let magnitude = hypot(x, y)
            guard magnitude.isFinite, magnitude > 0 else {
                throw PreparationError.invalidGeometry("Direction magnitude overflow or underflow")
            }
            let result = Vector2(x: x / magnitude, y: y / magnitude)
            guard finite(result) else { throw PreparationError.invalidGeometry("Non-finite direction") }
            return result
        }

        let outer = try sourceOuter.map(meters)
        let holes = try sourceHoles.map { try $0.map(meters) }
        // A finite scale alone does not ensure that transformed polygon arithmetic is finite.
        let outerArea = abs(PolygonMath.signedArea(outer))
        var netArea = outerArea
        guard outerArea.isFinite, outerArea > 0 else { throw PreparationError.invalidGeometry("Degenerate converted outer area") }
        for hole in holes {
            let holeArea = abs(PolygonMath.signedArea(hole))
            guard holeArea.isFinite, holeArea > 0 else { throw PreparationError.invalidGeometry("Degenerate converted hole area") }
            netArea -= holeArea
            guard netArea.isFinite else { throw PreparationError.invalidGeometry("Converted net area overflow") }
        }
        guard netArea > 0 else { throw PreparationError.invalidGeometry("Converted net area must be positive") }

        let selection: Selection
        switch options.neckSelection {
        case .automaticStandard:
            var base = parsed.outline.nozzleBase
            var direction = parsed.outline.nozzleDirection
            // Reproduce the saved producer's anchor. New drafts use the reader's default.
            if automaticAnchorPolicy == .holePreservingOuterSupportV2, !parsed.outline.decalFound {
                let outline = parsed.outline.outer
                let bottom = outline.map(\.y).min()!
                let support = outline.indices.filter { i in
                    let next = (i + 1) % outline.count
                    return outline[i].y == bottom && outline[next].y == bottom && outline[i].x != outline[next].x
                }
                if support.count == 1, let i = support.first {
                    base = (outline[i] + outline[(i + 1) % outline.count]) / 2
                }
            }
            // When a transverse cut hits two lobes together, try the nearest
            // two inclined supports so the automatic choice can isolate one cap.
            if automaticAnchorPolicy == .clockwiseSupport || automaticAnchorPolicy == .counterClockwiseSupport {
                let angle = (automaticAnchorPolicy == .clockwiseSupport ? -1.0 : 1.0) * .pi / 6
                direction = Vector2(x: direction.x * cos(angle) - direction.y * sin(angle),
                                    y: direction.x * sin(angle) + direction.y * cos(angle))
                base = parsed.outline.outer.max { $0.dot(direction) < $1.dot(direction) }!
            }
            // Reader outline is already y up. meters() takes resolved SVG y down.
            let suggestion = NozzleSuggestion(base: try meters(Vector2(x: base.x, y: -base.y)),
                                             direction: try unitDirection(x: direction.x, y: direction.y))
            selection = .automaticStandard(suggestion: suggestion)
        case .nozzle(let base, let dx, let dy):
            // Recover actual SVG aspect before normalization; direct (dx, -dy) is wrong.
            let request = NozzleSuggestion(base: try selectedPoint(base),
                                           direction: try unitDirection(x: frame.width * dx, y: -frame.height * dy))
            selection = .nozzle(request: request)
        case .preserveSVGNeck(let region):
            let converted = try region.map(selectedPoint)
            let regionArea = abs(PolygonMath.signedArea(converted))
            guard regionArea.isFinite, regionArea > 0 else {
                throw PreparationError.invalidGeometry("Converted region area overflow or degeneration")
            }
            selection = .preserveSVGNeck(region: converted)
        }
        let recipe = ConversionRecipe(sizePolicyRevision: sizePolicyRevision,
                                      automaticAnchorPolicy: automaticAnchorPolicy, frame: frame,
                                      bodyBoundsSVG: BoardRect(x: minX, y: minY, width: width, height: height),
                                      originSVG: origin, metersPerSVGUnit: scale, netMaterialAreaSVG: area,
                                      targetNetMaterialAreaSquareMeters: targetNetMaterialAreaSquareMeters,
                                      neckLengthMultiplier: options.neckLengthMultiplier)
        return Self(id: id, sourceSVG: sourceSVG, sourceSHA256: sourceHash, requestedOptions: options,
                    conversionRecipe: recipe, outer: outer, holes: holes, selection: selection)
    }

    private static func finite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }

    enum PreparationError: Error, Equatable {
        case sourceHashMismatch
        case frameMismatch
        case invalidGeometry(String)
    }
}
