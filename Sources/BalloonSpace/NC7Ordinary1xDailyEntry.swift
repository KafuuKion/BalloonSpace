import Foundation
import CryptoKit

/// Dedicated no-argument 1.x entry wiring. Stable storage is supplied by the
/// separately guarded checkpoint adapter; native storage/physics acceptance remains pending.
enum NC7Ordinary1xDailyEntry {
    #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
    static let bundleIdentifier = "com.balloonspace.svg-next-candidate"
    static let executableName = "BalloonSpaceSVGFuture"
    #elseif BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    static let bundleIdentifier = "com.balloonspace.liquid-followup-candidate"
    static let executableName = "BalloonSpaceSVGFuture"
    #elseif BALLOONSPACE_SVG_FUTURE
    static let bundleIdentifier = "com.balloonspace.svg-authoring-future"
    static let executableName = "BalloonSpaceSVGFuture"
    #else
    static let bundleIdentifier = "com.balloonspace.r141-optical-isolated-20261021"
    static let executableName = "BalloonSpaceR141OpticalIsolated"
    #endif
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    static let profileRequested = true
    #else
    static let profileRequested = false
    #endif
    #if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOONSPACE_LEGACY_RELEASE && BALLOONSPACE_NC7_ORDINARY1X_DAILY
    static let compiled = true
    #else
    static let compiled = false
    #endif

    /// A daily build requires its own identity and accepts normal no-argument startup.
    /// The original two opt-in candidate modes continue through their original gate.
    static func validate(arguments: [String], bundleID: String?, executable: String?,
                         profileRequested: Bool = NC7Ordinary1xDailyEntry.profileRequested,
                         compiled: Bool = NC7Ordinary1xDailyEntry.compiled) throws -> Bool {
        let dedicated = bundleID == bundleIdentifier || executable == executableName
        guard profileRequested || dedicated else { return false }
        guard profileRequested && compiled else {
            throw NC7OrdinaryAppCandidate.Failure("The dedicated ordinary1x daily profile is not compiled completely.")
        }
        guard bundleID == bundleIdentifier, executable == executableName else {
            throw NC7OrdinaryAppCandidate.Failure("The ordinary1x daily profile requires its own bundle and executable identity.")
        }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        var allowed: Set<String> = ["--legacy-world1-backend", "--debug-menu", LiquidReleaseBootstrap.headlessArgument,
                                    FrameCadenceDiagnostics.commandLineArgument]
        if arguments.contains(LiquidReleaseBootstrap.headlessArgument) {
            allowed.insert(LiquidReleaseBootstrap.observationArgument)
        }
        #if DEBUG || BALLOONSPACE_WINDOW_CAPTURE_QA
        allowed.insert(LiquidReleaseBootstrap.consumedInputCaptureArgument)
        #endif
        #else
        let allowed: Set<String> = ["--legacy-world1-backend", "--debug-menu"]
        #endif
        let options = Array(arguments.dropFirst())
        guard options.allSatisfy({ allowed.contains($0) }), Set(options).count == options.count else {
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            throw NC7OrdinaryAppCandidate.Failure("The native liquid candidate refuses unsupported launch options.")
            #else
            throw NC7OrdinaryAppCandidate.Failure("The ordinary1x daily profile refuses candidate, World2, liquid and unknown launch options.")
            #endif
        }
        return true
    }

    /// The six approved NC7 bytes and unchanged legacy hole bytes are a fixed set.
    /// Verify all files before loading or publishing any selected family.
    static let pinnedResources: [(path: String, bytes: Int, sha256: String)] = [
        ("NC7/accepted-index.json", 5174, "087316d54b9a5de0efe0df0d290abbfc64ab5dc40bd37c0730bf646dd4d0888f"),
        ("NC7/assets/bunny.nc7geometry.json", 1802064, "ac6a2171e82c0a877444a38ee387a3f94d353ed09adeb4dec648203605d15fec"),
        ("NC7/assets/heart.nc7geometry.json", 705268, "c467ebaf67a953dadc01f687af2de31f95a018abc662f67eabeca3f94143c91e"),
        ("NC7/assets/notes.nc7geometry.json", 3929720, "84bbf6696a93f645a4f11b499f70c4799494920f27f799fbcb4d7dd1c331781d"),
        ("NC7/assets/rabbit-cookie.nc7geometry.json", 2027243, "c9498f8bc0fe63a66592627da6b3a059940b766ddd0ac96cc1d1280dedc2f447"),
        ("NC7/assets/round.nc7geometry.json", 217133, "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81"),
        ("meshes/donut.balloonmesh", 1324198, "a018c2b793182ed4f4d4e075c449ed285e71f4e299a2724f16732d45e0530c01"),
        ("meshes/treble.balloonmesh", 936829, "7fed84648337c3bcfba1d922172eec6490905d71b70cd936d68f0c3f238f338b"),
    ]
    static func validateResourceSet(at root: URL) throws {
        for pin in pinnedResources {
            let data = try Data(contentsOf: root.appendingPathComponent(pin.path))
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard data.count == pin.bytes, digest == pin.sha256 else {
                throw NC7OrdinaryAppCandidate.Failure("Fixed daily resource identity mismatch: \(pin.path)")
            }
        }
    }
}
