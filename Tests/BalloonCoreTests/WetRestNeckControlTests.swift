import Testing
@testable import BalloonCore

@Suite struct WetRestNeckControlTests {
    @Test(arguments: ["donut", "treble"])
    func preservedBuiltInNeckAcceptsLiveSoftness(family: String) throws {
        let (world, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let material = try #require(try world.body(id).ordinaryMaterialArchive)
        #expect(material.preservesRegisteredAssetMaterial)
        #expect(world.world.canAdjustReferenceNeckSoftness(id))

        for value in [0.0, 100.0] {
            let snapshot = try world.step([.setNeckSoftnessOverride(id: id, value: value)])
            #expect(snapshot.balloons.first { $0.id == id }?.neckSoftnessOverride == value)
            let gain = try OrdinaryLocalNeckSoftness.stiffnessGain(value)
            #expect(try world.body(id).localNeckEffectiveGain(options: SolverOptions()) == gain)
        }

        let snapshot = try world.step([.setNeckSoftnessOverride(id: id, value: nil)])
        let balloon = try #require(snapshot.balloons.first { $0.id == id })
        #expect(balloon.neckSoftnessOverride == nil)
        let defaultGain = try OrdinaryLocalNeckSoftness.stiffnessGain(balloon.neckSoftnessDefault)
        #expect(try world.body(id).localNeckEffectiveGain(options: SolverOptions()) == defaultGain)
    }
}
