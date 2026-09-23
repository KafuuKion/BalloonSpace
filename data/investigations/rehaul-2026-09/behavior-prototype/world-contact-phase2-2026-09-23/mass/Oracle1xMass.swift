import Foundation

// Read-only 1.x oracle for calculate-normal-mass.py: builds the 1.x SoftBalloon and GasNetwork of one mesh asset with
// MeshInstantiation.makeBalloon (fill 1, air), moves it to the chosen keyframe, or builds a regular N-gon blob chamber
// (asset lambda_std, no throat), and prints its latex, content, added and displaced masses. Compiled together with
// Sources/BalloonCore/*.swift (unchanged) by run-mass.sh. Usage: oracle <asset> <standard|deflated|max> | oracle disc R N.
@main
struct Oracle1xMass {
    static func main() throws {
        let arguments = CommandLine.arguments
        let path = arguments[1]
        let soft: SoftBalloon
        let gas: GasNetwork
        if path == "disc" {
            let radius = Double(arguments[2])!
            let count = Int(arguments[3])!
            let points = (0..<count).map { k in
                Vector2(x: radius * cos(2.0 * Double.pi * Double(k) / Double(count)), y: radius * sin(2.0 * Double.pi * Double(k) / Double(count)))
            }
            let region = Region(name: "c0", kind: .chamber, vertexIDs: Array(0..<count),
                                standardArea: PolygonMath.signedArea(of: points, indices: Array(0..<count)), lambdaStd: BalloonCalibration.lambdaStd)
            soft = SoftBalloon(positions: points, regions: [region])
            gas = GasNetwork(balloon: soft)
        } else {
            let asset = try BalloonMeshAsset.load(try Data(contentsOf: URL(fileURLWithPath: path)))
            (soft, gas) = MeshInstantiation.makeBalloon(asset: asset)
            switch arguments[2] {
            case "standard": break
            case "deflated": soft.setPositions(asset.keyframes.deflated, resetVelocity: true)
            case "max": soft.setPositions(asset.keyframes.max, resetVelocity: true)
            default: fatalError("keyframe")
            }
        }
        _ = gas
        let env = GasEnvironment.standardAir
        var options = SolverOptions()
        options.gravityEnabled = true
        soft.updateMasses(env: env, options: options)
        let latex = soft.latexMassPerVertex.reduce(0.0, +)
        var content = 0.0
        var displacedVolume = 0.0
        var regions: [[String: Any]] = []
        for region in soft.regions {
            content += region.gasMass
            displacedVolume += region.volume()
            regions.append([
                "name": region.name, "throat": region.isThroat, "area_m2": region.area, "volume_m3": region.volume(),
                "moles": region.moles, "gas_mass_kg": region.gasMass, "thickness_scale": region.thicknessScale,
                "lambda_std": region.lambdaStd, "perimeter0_m": region.perimeter0,
                "tube": region.volumeModel == .tube,
            ])
        }
        // 1.x per-vertex gravity and buoyancy sums (each vertex carries the share of its regionOfVertex only).
        var vertexGravity = 0.0
        var vertexBuoyancy = 0.0
        for i in 0..<soft.latexMassPerVertex.count {
            vertexGravity += soft.latexMassPerVertex[i]
            let ri = soft.regionOfVertex[i]
            if ri >= 0 {
                let region = soft.regions[ri]
                vertexGravity += region.gasMass / Double(region.vertexIDs.count)
                vertexBuoyancy += env.density * region.volume() / Double(region.vertexIDs.count)
            }
        }
        let out: [String: Any] = [
            "asset": arguments.dropFirst().joined(separator: " "),
            "air_density_kg_m3": env.density,
            "latex_mass_kg": latex,
            "content_mass_kg": content,
            "added_mass_kg": options.addedMassCoefficient * env.density * displacedVolume,
            "displaced_air_mass_kg": env.density * displacedVolume,
            "inertial_mass_kg": soft.masses.reduce(0.0, +),
            "vertex_gravity_mass_kg": vertexGravity,
            "vertex_buoyancy_mass_kg": vertexBuoyancy,
            "regions": regions,
        ]
        let data = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
}
