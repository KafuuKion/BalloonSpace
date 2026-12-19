// Headless side-press probe (Batch B): Round + Heart on the normal layer, pressed
// between a moving side window and the right screen edge, on the same World
// construction the app uses (R141OwnedAppRuntime.makeRuntimeWorld +
// NC7OrdinaryWorldConstruction.prepareDaily). Measures same-layer overlap area of
// the two physical outlines per frame and renders a few PNG frames.
//
// Usage: sidepress-probe <repo-root> <out-dir> [gapFraction=0.6] [speed=0.4] [hold=3] [channel=0] [mode]
// "gdonut" also births a Donut far left, outside the press, so its per-frame cost
// is in the physics step timing; overlap and jumps still cover only Round+Heart.
// "feel" (mode 0 with gap/speed/hold/channel placeholders) drops a Round from 1.6 m and
// drags it; BS_FRAMES=<dir> BS_LABEL=<text> writes its frames, BS_FEEL_CSV=<file> the
// per-frame samples, BS_KNOBS="vib=0,..." overrides public solver statics (diagnosis).
// BS_GRAB_AT=area|h:<f> moves the grab from the vertex mean to the area centroid or a height
// fraction; an extra "area-centroid drag:" line measures lag from the area centroid.
// "wsweep" (mode 7, placeholders 0.6 0.4 3 0) runs the one-sample window sweep matrix on the
// App's World (WindowSweep.swift; BS_WS_* env, knobs wsweep/wsweepk/wsweepbo).
// "rpop" (mode 7, placeholders 0.6 0.4 3 0) maps returns from a retreat under window motions
// (RetreatPop.swift; BS_RP_* env).
// Release build only. Writes nothing into the repository.
import Foundation
import CoreGraphics
import ImageIO
import CoreText
import UniformTypeIdentifiers
import BalloonCore
import simd

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: sidepress-probe <repo-root> <out-dir> [gapFraction] [speed] [hold]"); exit(2) }
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let out = URL(fileURLWithPath: args[2], isDirectory: true)
let gapFraction = args.count > 3 ? Double(args[3])! : 0.6
let speed = args.count > 4 ? Double(args[4])! : 0.4
let hold = args.count > 5 ? Double(args[5])! : 3.0
// >0: a static ceiling window from the first frame, its lower edge this many
// metres above the bottom, so the pair cannot escape by stacking (1-D corridor).
let channel = args.count > 6 ? Double(args[6])! : 0
// "gdonut" (or "donut"): the approved Donut asset on the general single-cavity
// route, as every Donut is born. Suffix "-press" puts the Donut into the press
// instead of the Heart.
let donutMode = args.count > 7 ? args[7] : ""
let generalDonut = donutMode.hasPrefix("gdonut") || donutMode == "donut" || donutMode == "donut-press"

let donutInPress = donutMode.hasSuffix("-press")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// Same daily material selection as NC7OrdinaryWorldConstruction.prepareDaily.
let resources = root.appendingPathComponent("Resources")
let index = try Data(contentsOf: resources.appendingPathComponent("NC7/accepted-index.json"))
var policies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:]
var assets: [BalloonMeshAsset] = []
for policy in [NC7LegacyGeometryAdapter.CompatibilityPolicy.current1xSingleBodyV1] + NC7OrdinaryFamilyGeometry.addedPolicies {
    let family = policy.descriptor.family
    let recipe = try LocalNeckMaterialRecipe.prepare(indexData: index,
        resourceData: Data(contentsOf: resources.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
        family: family, policy: policy)
    policies[BalloonShape(rawValue: family)!] = .authenticatedLocalNeck(recipe)
    assets.append(recipe.sourceBoundAsset)
}

// BS_WALLCLOCK=1: the many/drag cost lines time wall clock instead of this thread's CPU (parallel stages).
let perfClock = ProcessInfo.processInfo.environment["BS_WALLCLOCK"] == "1" ? CLOCK_UPTIME_RAW : CLOCK_THREAD_CPUTIME_ID
// BS_KNOBS="name=value,...": diagnostic overrides of public solver statics (feel investigation).
var settings = PhysicsSettings()
// BS_WFRIC=<slider 0-100>: window friction slider for every mode (diagnosis; default 60).
if let w = ProcessInfo.processInfo.environment["BS_WFRIC"], let v = Double(w) { settings.windowFrictionSlider = v }
var knobSubsteps = 4
for item in (ProcessInfo.processInfo.environment["BS_KNOBS"] ?? "").split(separator: ",") {
    let kv = item.split(separator: "="), key = String(kv[0]), value = Double(kv.count > 1 ? String(kv[1]) : "") ?? .nan
    switch key {
    case "vib": PhysicsWorld.vibrationDamping = value
    case "vibtau": PhysicsWorld.vibrationDampingTau = value
    case "vmax": PhysicsWorld.maxVertexSpeed = value
    case "cnd": PhysicsWorld.contactNormalDamping = value
    case "bend": PhysicsWorld.membraneBendingScale = value
    case "iters": PhysicsWorld.membraneIterations = Int(value)
    case "sub": knobSubsteps = Int(value)
    case "soft": settings.softness = value
    case "tonp": SoftBalloon.transportOnlyNewPenetration = value != 0
    case "gasload": SoftBalloon.gasLoadNeckResponse = value != 0
    case "localfill": SoftBalloon.localFillEnabled = value != 0
    case "lfsec": SoftBalloon.localFillSeconds = value
    case "lfnarrow": SoftBalloon.localFillNarrowExponent = value
    case "lfleast": SoftBalloon.localFillLeastShare = value
    case "lfedge": SoftBalloon.localFillEdgeChange = value
    case "lfneck": SoftBalloon.localFillNeckShiftMode = Int(value)
    case "lfpm": SoftBalloon.localFillPressureModel = value != 0   // local fill from the latex pressure response (0: arrival-delay field)
    case "lfreach2": SoftBalloon.localFillReach = value
    case "lfcouple": SoftBalloon.localFillCoupling = value
    case "lfopen": SoftBalloon.localFillOpenFraction = value
    case "lftube": SoftBalloon.localFillTubeWeight = value
    case "lfpedge": SoftBalloon.localFillPressureEdgeChange = value
    case "lfahead": SoftBalloon.localFillAhead = value
    case "lfchain": SoftBalloon.localFillChainPlacement = value != 0   // goal by chain placement from the mouth (not per-vertex paths)
    case "lfsections": SoftBalloon.localFillSectionPlacement = value != 0
    case "shoulderload": SoftBalloon.gasAreaShoulderResponseEnabled = value != 0
    case "shouldershift": SoftBalloon.gasAreaShoulderReceiverShift = value
    case "shoulderdonor": SoftBalloon.gasAreaShoulderDonorScale = value
    case "neckwclamp": SoftBalloon.neckWidthClampEnabled = value != 0
    case "arealocalcontact": SoftBalloon.diagnosticSkipAreaLocalContact = value == 0
    case "lfslack": SoftBalloon.localFillSlackRamp = value   // pressure model: edge allowance grows over this share of deflated->standard (0 off)
    case "lfwidth": SoftBalloon.localFillWidthExponent = value
    case "lfchan": SoftBalloon.localFillChannel = value   // internal gas channel (Q82): localFillSeconds per ln(chamber/own width), 0 off
    case "lfreach": SoftBalloon.localFillChannelReach = value   // channel: how far the wider chamber may lie, own widths
    case "lfchcap": SoftBalloon.localFillChannelCap = value   // channel: wait at most this x own arrival delay (0: no cap)
    case "lfchneck": SoftBalloon.localFillChannelSkipsNeck = value != 0   // channel: neck tube/flare keep their arrival
    case "tensonly": SoftBalloon.chamberEdgesTensionOnly = value != 0
    case "orderguard": SoftBalloon.membraneOrderGuard = value != 0
    case "sleepv": PhysicsWorld.sleepMaxSpeed = value   // idle sleep still threshold, m/s (0: never still)
    case "ordc": SoftBalloon.contactOrderOnFlatFaces = value != 0   // flat-face contact keeps the outline's material order
    case "ordw": SoftBalloon.contactOrderOnLoadedWalls = value != 0   // flat-face material order also applies on window-loaded static walls
    case "marea": SoftBalloon.chamberAreaFollowsMouthOutline = value != 0   // chamber area gradient at the mouth follows the outline, not the root chord
    case "ordb": SoftBalloon.contactOrderBridgesNearFace = value != 0   // flat-face order runs include vertices resting just off the face next to a contact
    case "ordl": SoftBalloon.contactOrderLaysBridgedOnFace = value != 0   // a resting vertex put back in order is laid on the face
    case "wallgap": SoftBalloon.freeWallGapFloor = value / 1000   // facing cleft walls stop closing at min(this mm, goal gap, start gap) (0 off)
    case "wallgapring": SoftBalloon.freeWallGapMinRing = Int(value)
    case "wallgappasses": SoftBalloon.freeWallGapPasses = Int(value)
    case "wallgaparc": SoftBalloon.freeWallGapMinArc = value
    case "wallgappeer": SoftBalloon.freeWallGapLeavesPeerContact = value != 0   // wall gap also leaves vertices another balloon's contact moved alone
    case "areabridge": SoftBalloon.gasAreaBridgeVertexOnce = value != 0   // holed chamber: the bridge vertex takes its area push once (0 off)
    case "vturn": SoftBalloon.visibleTurnLimit = value   // visible turn (2 mm arms) may exceed the goal shape's by at most this many degrees (0 off)
    case "vturnarm": SoftBalloon.visibleTurnArm = value / 1000   // arm of that turn, mm
    case "vturnpass": SoftBalloon.visibleTurnPasses = Int(value)   // Gauss-Seidel sweeps of the limit per substep (8)
    case "vturnfold": SoftBalloon.visibleTurnPullsFoldBack = value != 0   // also pull a fold-back vertex back inside its chord
    case "vturninterp": SoftBalloon.visibleTurnInterpolatesArms = value != 0   // arm ends exactly at the arc length (1) or at the next whole vertex (0)
    case "vturncontact": SoftBalloon.visibleTurnLeavesContact = value != 0   // 1: vertices pressed on a wall/window are not moved by the limit
    case "vturnspread": SoftBalloon.visibleTurnSpreadsCorrection = value != 0   // tent-shaped correction over the arms (1, default) or three point loads (0)
    case "bendlim": SoftBalloon.membraneBendLimit = value; SoftBalloon.diagnosticBendLimitRecording = value > 0   // membrane bend limit: turn cap floor in degrees (0 off); cap = max(this, |goal turn| + bendlimover); prints its moves per scenario
    case "bendlimover": SoftBalloon.membraneBendLimitOverGoal = value   // degrees above the goal shape's turn the cap allows (30)
    case "bendlimarm": SoftBalloon.membraneBendLimitArm = value / 1000   // arm of the turn, mm (2)
    case "bendlimpass": SoftBalloon.membraneBendLimitPasses = Int(value)   // Gauss-Seidel sweeps per substep (4)
    case "bendlimpress": SoftBalloon.membraneBendLimitPressed = Int(value)   // pressed vertices: 0 stay, 1 slide or leave (default), 2 slide only
    case "bendlimconvex": SoftBalloon.membraneBendLimitConvexOnly = value != 0   // 1: only convex turns are limited
    case "bendlimtr": SoftBalloon.membraneBendLimitTransport = value != 0   // 1: positions and history move together (default)
    case "bendlimwall": SoftBalloon.membraneBendLimitWallsHold = value != 0   // 1: vertices a screen wall pressed stay (default)
    case "bendlimscope": SoftBalloon.membraneBendLimitScope = Int(value)   // 0 all turns; 1 not near a screen wall contact; 2 only near a window contact; 3 window or balloon
    case "bendlimdepth": SoftBalloon.membraneBendLimitMaxWindowDepth = value / 1000   // mm: skip a body whose window penetration this substep exceeded this (0 off)
    case "bendlimmax": SoftBalloon.membraneBendLimitMaxStep = value / 1000   // mm: one correction moves its vertex at most this far (0 off)
    case "bendlimmerged": SoftBalloon.membraneBendLimitMergedEdge = value / 1000   // mm: a pressed vertex with an edge shorter than this stays (0 off)
    case "bendlimareag": SoftBalloon.membraneBendLimitAreaGuard = Int(value)   // area guard: 1 positive -> nonpositive only, 2 also deeper below zero (default)
    case "bendlimarea": SoftBalloon.membraneBendLimitKeepsAreas = value != 0   // 1: a call that leaves a region without area is undone (default)
    case "wload": SoftBalloon.windowContactFrictionFromLoad = value != 0   // late window contact keeps no velocity into the window; friction from its own load
    case "wloadabs": SoftBalloon.windowContactLoadIgnoresWindowAdvance = value != 0   // wload: the late pass does not give a vertex the speed of a window advancing on it
    case "wloadmov": SoftBalloon.windowContactLoadMovingOnly = value != 0   // wload only at moving windows; static windows keep the transport
    case "wgone": PhysicsWorld.departedWindowWithdraws = value != 0   // a window that disappears while pressing a balloon withdraws from it at a bounded speed
    case "wgonev": PhysicsWorld.departedWindowSpeedScale = value   // that speed as a multiple of retreatMaxSpeed (default 0.25)
    case "pinhold": PhysicsWorld.pinHoldsTouchedMaterial = value != 0   // pin holds the touched membrane where it is
    case "handgrip": PhysicsWorld.handOrientationGrip = Int(value)   // hand-orientation hold: 0 P-D on the velocity field (old), 1 grip (achieved rotation, strength-bounded slip)
    case "gripfreq": PhysicsWorld.handGripFrequencyScale = value   // grip stiffness as a multiple of the grab frequency
    case "gripint": PhysicsWorld.handGripIntegralSeconds = value   // grip integral time, s (0 off)
    case "gripstrength": PhysicsWorld.handGripStrengthScale = value   // grip strength (torque cap) as a multiple of the grab force limit at the lever
    case "grabhold": PhysicsWorld.grabHoldsTouchedPoint = Int(value)   // 0 grip mean onto cursor, 1 grip re-weighted to the click, 2 grip held where it is
    case "gripskin": PhysicsWorld.grabGripBySkinLength = value != 0   // grab grip prior per outline length
    case "gasmass": SoftBalloon.gasMassDistribution = Int(value)   // gas and added mass: 0 per vertex, 1 per rest length, 2 per enclosed-area share, 3 the same fixed from the standard shape, 4 as 3 with a floor of half the equal share
    case "areauni": SoftBalloon.gasAreaResponseUniform = value != 0   // chamber area pass: pressure-uniform correction (momentum kept), not divided by vertex mass
    case "areasmooth": SoftBalloon.gasAreaSmoothHalfWidth = Int(value)   // with areauni: area correction = gradient averaged over +-n outline neighbours
    case "asarc": SoftBalloon.gasAreaSmoothByArcLength = value != 0   // that average spans n mean edge lengths of outline instead of n vertices
    case "areafoldclip": SoftBalloon.gasAreaFoldClip = value != 0   // uniform area pass: no new crossing of edges within the local ring
    case "areafoldring": SoftBalloon.gasAreaFoldClipRing = Int(value)   // with areafoldclip: edge pairs up to n apart along the loop (0 = all)
    case "areamouthrigid": SoftBalloon.gasAreaMouthRigid = value != 0   // uniform area pass moves the knot's mouth piece as one rigid body
    case "areamouthroots": SoftBalloon.gasAreaMouthRigidRoots = value != 0   // with areamouthrigid: roots in the rigid piece (1) or with the neck wall (0)
    case "areafoldkeep": SoftBalloon.gasAreaFoldClipKeep = value   // with areafoldclip: share of the distance to first contact a clipped pair keeps
    case "relax": PhysicsWorld.membraneRelax = value   // iterative membrane Jacobi under-relaxation (all families)
    case "crelax": SoftBalloon.membraneCoarseRelaxScale = value   // relax factor for coarse strides
    case "crelaxfrom": SoftBalloon.membraneCoarseRelaxFromStride = Int(value)   // first stride the coarse relax factor applies to
    case "nonotesrelax": SoftBalloon.membraneSkipNotesRelax = value != 0
    case "parbody": PhysicsWorld.parallelBodyStages = value != 0   // per-body prediction, internal constraints and endpoint preparation one body per worker (default on)
    case "parmin": PhysicsWorld.parallelBodyStagesMinBalloons = Int(value)   // fewest balloons that use the parallel body stages (default 6)
    case "edgelimit": SoftBalloon.membraneEdgeCollapseLimit = value   // iterative membrane: max fraction of an edge one stride correction may remove (0 off)
    case "edgemode": SoftBalloon.membraneEdgeCollapseMode = Int(value)   // 1 trim the pair along the edge, 2 scale the stride relax
    case "thrwhole": SoftBalloon.throatMovesWholeAtWindow = value != 0   // throat leaves a window as a whole (deepest projection), not per vertex
    case "mfloor": SoftBalloon.mouthSolidAreaFloor = value   // tied mouth piece keeps >= this fraction of its deflated area (0 off)
    case "mfloorat": SoftBalloon.mouthSolidAreaFloorStages = Int(value)   // mfloor where: 1 area pass, 2 after late contacts, 3 both
    case "mfloortr": SoftBalloon.mouthSolidAreaFloorTransport = value != 0   // mfloor correction as transport (no velocity)
    case "mfloorpass": SoftBalloon.mouthSolidAreaFloorPasses = Int(value)   // mfloor linearised passes per application
    case "mfloorsp": SoftBalloon.mouthSolidAreaFloorSpread = value / 1000   // mfloor: neck wall beyond a root follows it over this arc, mm (0 off)
    case "mfloormax": SoftBalloon.mouthSolidAreaFloorMaxStep = value / 1000   // mfloor: largest move of a mouth vertex per application, mm (0 none)
    case "mfloorinv": SoftBalloon.mouthSolidAreaFloorInversionTolerance = value   // mfloor: skip a piece with area below -this x floor
    case "mcap": SoftBalloon.mouthSolidCap = value   // window-pressed mouth piece fitted rigidly to its keyframe shape, this fraction per application (0 off)
    case "mcapat": SoftBalloon.mouthSolidCapStages = Int(value)   // mcap where: 1 end of area pass, 2 after late contacts, 3 both
    case "mcapmax": SoftBalloon.mouthSolidCapMaxStep = value / 1000   // mcap: largest move of a mouth vertex per application, mm (0 none)
    case "mcapsp": SoftBalloon.mouthSolidCapSpread = value / 1000   // mcap: neck wall beyond a root follows it over this arc, mm (0 off)
    case "mcapscope": SoftBalloon.mouthSolidCapScope = Int(value)   // mcap acts while pressed by: 1 a window, 2 a window or balloon, 0 always
    case "mcapwall": SoftBalloon.mouthSolidCapWallPlanes = value != 0   // mcap: screen-wall planes on the piece also keep the fit out
    case "mcaptr": SoftBalloon.mouthSolidCapTransport = value != 0   // mcap correction as transport (no velocity)
    case "mcapcomp": SoftBalloon.mouthSolidCapCompressedBelow = value   // mcap acts only below this fraction of the keyframe area (0 always)
    case "mcapct": SoftBalloon.mouthSolidCapContactWhole = value != 0   // mcap: piece leaves the faces whole by the full penetration (step cap on shape only)
    case "mcapctr": SoftBalloon.mouthSolidCapContactTransport = value != 0   // mcap: that contact part as transport (default on)
    case "mcapchord": SoftBalloon.mouthSolidCapChordBelow = value   // mcap: below this area fraction orient the piece by its root chord
    case "mcapsolo": SoftBalloon.mouthSolidCapWindowsOnly = value != 0   // mcap: skip while a balloon or screen wall also presses the piece
    case "mcapneck": SoftBalloon.mouthSolidCapFlatNeck = Int(value)   // mcap skips while this many neck vertices beyond a root are window-pressed (0 off)
    case "mfloorscope": SoftBalloon.mouthSolidAreaFloorScope = Int(value)   // mfloor acts while pressed by: 1 a window, 2 a window or balloon, 0 always
    case "mgsmooth": SoftBalloon.membraneCoarseSmoothFraction = value   // iterative membrane: coarse stride corrections box-averaged over +-value*stride vertices
    case "mggate": SoftBalloon.membraneCoarseSmoothSlackGated = value != 0   // mgsmooth blended in by (1 - membrane slack fade): taut membranes unchanged
    case "mgpasses": SoftBalloon.membraneCoarseSmoothPasses = Int(value)   // box passes for mgsmooth (2: triangle kernel)
    case "membranestages": SoftBalloon.diagnosticMembraneStages = value != 0   // BS_STAGEDUMP also reports after each stride of each membrane sweep
    case "nmsamples": SoftBalloon.nearestMembraneSamples = Int(value)   // gasmass=5 area samples per region
    case "rubber": SoftBalloon.latexMassByThickness = value != 0   // gasmass=5: latex per rest length x thickness (knot/lip thickening)
    case "cndleft": ContactSolver.contactNormalDampingOnLeftVelocity = value != 0   // contact normal damping on the velocity the substep leaves (0: start-of-substep velocity via history)
    case "bfavg": ContactSolver.contactFrictionAveraging = Int(value)   // inter-balloon friction as a Jacobi average: 1 per vertex, 2 per row; 3 sequential (Gauss-Seidel) friction; 9 sequential between balloons at rest, default while moving (0 off)
    case "bfbody": ContactSolver.contactFrictionJacobiBodySpeed = value / 1000   // mode 9: body mean speed (mm/s) above which a row keeps Jacobi friction
    case "bfric": settings.balloonFrictionSlider = value   // balloon friction slider (default 80: mu 1)
    case "ssf": PhysicsWorld.substepStaticFriction = Int(value)   // static friction over the whole substep: 0 off, 1 bodies holding water, 2 every body, 3 bodies holding water and every body the sleep logic counts still
    case "ssfp": PhysicsWorld.substepStaticFrictionPatch = value != 0   // with ssf: hold only the contact patch's mean slide
    case "crushhold": PhysicsWorld.crushRetreatNeedsWindowHold = Int(value)   // crush retreat only while its window release would be blocked: 0 off, 1 bodies holding liquid, 2 every body
    case "vxt": PhysicsWorld.storedVelocityExcludesTransport = value != 0   // body velocities read the real motion (history transport kept apart; motion unchanged)
    case "lss": PhysicsWorld.liquidSurfaceSleepsSettled = value != 0   // with liquid surfaces on: a body with liquid may sleep once its surfaces are level
    case "deepv": PhysicsWorld.deepPairCancelsApproach = Int(value)   // deep-pair separation cancels the pair's approach (inelastic): 1 always, 2 resting supports only (gap within one step); 0 pure transport
    case "cornerrows": ContactSolver.contactConcaveCornerRows = value != 0   // a point in a peer's concave corner gets a row against both walls
    case "spawnbox": PhysicsWorld.spawnPlacesCheckedBox = value != 0   // 0: vertex mean on the checked box centre (old birth placement)
    case "l3centre": PhysicsWorld.l3DiscCentre = Int(value)   // L3 wall/window disc centre: 0 vertex mean (old), 1 area centroid
    case "deeparea": PhysicsWorld.deepPairCentre = Int(value)   // deep-pair rule centre: 0 vertex mean (old), 1 area centroid
    case "deepover": PhysicsWorld.deepPairNeedsOverlap = Int(value)   // deep pairs (outside L3) only while a vertex of one is inside the other (2: unless a window touched either)
    case "sleepband": PhysicsWorld.sleepJitterBand = value / 1000   // idle sleep: a frame faster than sleepMaxSpeed still counts while every vertex stays within this band (mm) of the still anchor (0 off)
    case "quietnosleep": PhysicsWorld.quietCountWithoutSleep = value != 0   // the stillness count (substepStaticFriction 3's hold) also while idle sleep is off
    case "l3pair": PhysicsWorld.l3PairDiscCentre = Int(value)   // L3 ball-ball disc centre: 0 as the deep-pair rule (deeparea), 1 area centroid
    case "l3deep": PhysicsWorld.l3WallByDeepestVertex = value != 0   // L3 wall/window contact by the deepest outline vertex (0: equal-area disc)
    case "closurepasses": PhysicsWorld.latePeerClosurePasses = Int(value)   // late peer closure passes per substep (4)
    case "seamarea": ContactSolver.seamSeparationAreaCentroid = value != 0   // closure separation line between area centroids
    case "closuremax": ContactSolver.closureMaxCorrection = value   // per-vertex limit of one closure pass, m (0: maxCorrection 0.01)
    case "closurev": ContactSolver.closureCancelsApproach = value != 0   // closure rows cancel the substep's relative approach (inelastic)
    case "emptyease": GasNetwork.emptyEndProfileMode = Int(value)   // gas ramp timing near empty: 0 old, 1 ramps from/to zero, 2 all dry ramps below standard
    case "evspeed": GasNetwork.emptyEndVisibleSpeed = value   // gas-adding ramps lengthened so sqrt(cavity area) moves at most this fast, m/s (0 off)
    case "evscope": GasNetwork.emptyEndVisibleSpeedScope = Int(value)   // evspeed applies to 1 puffs, 2 also standard/MAX presets
    case "wsweep": PhysicsWorld.windowSweepCarry = Int(value)   // window sweep carry: 0 off, 1 re-step of a refused swept frame (default), 2 every sweep
    case "wsweepk": PhysicsWorld.windowSweepCarryCompression = value   // share of the body's depth the sweep may still press flat before carrying (0 = rigid carry, default)
    case "wsweepbo": PhysicsWorld.windowSweepCarryOnBackoff = value != 0   // also re-step a swept frame whose endpoint backed off (off)
    case "rext": PhysicsWorld.retreatReturnExtrusion = value != 0   // normal-layer entry: window push bounded by retreatMaxSpeed, toward region sides with room but not against the exit; entry lasts while it binds (on since 2026-12-06; rext=0 for the old return)
    case "rcut": PhysicsWorld.retreatReturnMaxCut = value   // return from a retreat waits while windows cut the outline deeper than this share of its free width (0 off)
    case "wallpinch": PhysicsWorld.closingWallPinch = Int(value)   // a window closing a body against the display wall opposite it retreats it once the gap is under the allowed squeeze: 0 off, 1 current gap, 2 one step ahead
    case "wpescape": PhysicsWorld.closingWallPinchEscape = Int(value)   // with wallpinch: a window that reached the body in its current sample counts as touching it, and a window that presses only part of it retreats it when it cannot clear the window's open end at maxFrameDisplacement per frame before the gap is under the allowed squeeze (0 off)
    case "cfend": PhysicsWorld.refuseCollapsedFrameEnd = value != 0   // refuse a frame that ends with a balloon at nonpositive numerical area (on since 2026-12-06; cfend=0 accepts it as before)
    case "rcvease": PhysicsWorld.recoveryRetreatEasesOut = value != 0   // a retreat the refused-frame recovery forced re-inflates under the corridor recovery bound (off)
    case "rcvend": PhysicsWorld.recoveryRetreatEasesOutAfterPasses = value != 0   // a retreat the refused-frame recovery forced is bounded after the last position pass of each substep, at maxFrameDisplacement per frame (off; replaces rcvease for these retreats)
    case "l3cap": PhysicsWorld.l3RigidPushCap = value != 0   // L3 disc push translates at most max(maxFrameDisplacement / substeps, the pushing wall's or window's travel) per substep; the rest in later substeps (off)
    case "layerentry": PhysicsWorld.retreatLayerEntryBound = Int(value)   // every front/behind entry (retreat, setLayer, pin, grab restore) bounded like rcvend for 0.35 s while not held: 0 off, 1 from the substep start, 2 from the start carried by the rigid velocity (off; rcvend's bodies are not bounded twice)
    default: print("unknown knob \(key)"); exit(2)
    }
}
if let k = ProcessInfo.processInfo.environment["BS_KNOBS"] { print("knobs:", k) }
if ProcessInfo.processInfo.environment["BS_MFLOORLOG"] == "1" { SoftBalloon.diagnosticMouthFloorLog = true }
if args.count > 7 && args[7] == "pintest" {
    // AttachmentTests.testPinHoldsHeliumBalloonWithoutLockingRotation on its own world (the
    // XCTest bundle cannot run with Command Line Tools only), for both pin variants.
    for hold in [false, true] {
        PhysicsWorld.pinHoldsTouchedMaterial = hold
        let w = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))])
        func run(_ seconds: Double, _ commands: [WorldCommand]) throws -> WorldSnapshot {
            var s = try w.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            for _ in 0..<max(Int(seconds * 60) - 1, 0) { s = try w.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            return s
        }
        var s = try run(0.1, [.addBalloon(shape: .round, color: .rose, count: 1)])
        let id = s.balloons[0].id
        guard let body = w.body(of: id) else { print("no body"); exit(1) }
        s = try run(0.1, [.setGas(id: id, species: .helium)])
        let pinPoint = body.centroid + Vector2(x: 0.0, y: -0.14)
        let nearest0 = body.positions.map { $0.distance(to: pinPoint) }.min()!
        s = try run(3.0, [.pin(id: id, worldPoint: pinPoint)])
        let nearest = body.positions.map { $0.distance(to: pinPoint) }.min()!
        let maxSpeed = body.velocities.map(\.length).max() ?? 0
        print(String(format: "%@: pinned %@, nearest vertex to pin point %.4f m at pin, %.4f m after 3 s (test < 0.02), centroid %.4f above pin point (test > 0.1), max speed %.3f m/s (test < 0.5)",
                     hold ? "hold material" : "anchor to point", s.balloons[0].isPinned ? "yes" : "no", nearest0, nearest,
                     body.centroid.y - pinPoint.y, maxSpeed))
    }
    exit(0)
}
let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
    birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
    selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
world.transactionalFrames = true
/// The approved Donut geometry payload on the general single-cavity route (as the app loads it).
func generalDonutAsset() throws -> BalloonMeshAsset {
    let r141 = resources.appendingPathComponent("R141Owned")
    let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: Data(contentsOf: r141.appendingPathComponent("accepted-index.json")),
        resourceData: Data(contentsOf: r141.appendingPathComponent("donut.nc7geometry.json")), family: .donut)
    let raw = try JSONSerialization.jsonObject(with: prepared.content.rawResource) as! [String: Any]
    let donutAsset = try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!))
    return donutAsset.singleCavity() ?? donutAsset
}
if generalDonut { assets.append(try generalDonutAsset()) }
// Treble as the app registers it (approved geometry, general single-cavity route).
do {
    let r141 = resources.appendingPathComponent("R141Owned")
    let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: Data(contentsOf: r141.appendingPathComponent("accepted-index.json")),
        resourceData: Data(contentsOf: r141.appendingPathComponent("treble.nc7geometry.json")), family: .treble)
    let raw = try JSONSerialization.jsonObject(with: prepared.content.rawResource) as! [String: Any]
    assets.append(try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!)))
}
// BS_PRESS_SHAPE=<shape> replaces the Heart in the press (e.g. treble).
let pressShape = ProcessInfo.processInfo.environment["BS_PRESS_SHAPE"].flatMap { BalloonShape(rawValue: $0) }
// Typical 1512x982 pt display mapped to 3.32 m, backing scale 2.
let display = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
let pointsPerMeter = 1512.0 / display.width
world.numericalContactMetersPerPixel = 1 / (pointsPerMeter * 2)
let dt = 1.0 / 60, substeps = knobSubsteps
if args.count > 7 && args[7] == "wsweep" {
    // Window crossing a balloon between two samples (WindowSweep.swift).
    runWindowSweep(policies: policies, catalog: assets.filter { $0.shape != "donut" } + [try generalDonutAsset()],
                   base: settings, substeps: substeps)
    exit(0)
}
if args.count > 7 && args[7] == "rpop" {
    // Returns from a retreat under window motions (RetreatPop.swift).
    runRetreatPop(policies: policies, catalog: assets.filter { $0.shape != "donut" } + [try generalDonutAsset()],
                  base: settings, substeps: substeps)
    exit(0)
}
// BS_ROWSTAT=<frames>: inter-balloon contact rows of the early (friction) pass per block of
// frames (drag settle and side press): rows per frame, depth mean/max, |slide| mean, the share
// clamped at the Coulomb bound, and the share whose slide reverses its sign from the row's
// previous substep at the same vertex (a period-2 dither).
var rowStatFrame = 0
if let spec = ProcessInfo.processInfo.environment["BS_ROWSTAT"], let block = Int(spec), block > 0 {
    var bucket = -1, rows = 0, penSum = 0.0, penMax = 0.0, slideSum = 0.0, clamped = 0, flips = 0, paired = 0
    var frames = Set<Int>(), lastSlide: [ObjectIdentifier: [Int: (Int, Double)]] = [:]
    ContactSolver.diagnosticPairRowHook = { a, v, e, e0, e1, t, pen, n, slide, corr, kind in
        guard kind == 0, a !== e else { return }
        let b = rowStatFrame / block
        if b != bucket {
            if rows > 0 {
                print(String(format: "rowstat f%d-%d rows/frame %.1f pen mean %.3f max %.3f mm |slide| mean %.3f mm clamped %.0f%% flips %.0f%%",
                    bucket * block, bucket * block + block - 1, Double(rows) / Double(max(frames.count, 1)), penSum / Double(rows) * 1000, penMax * 1000,
                    slideSum / Double(rows) * 1000, 100 * Double(clamped) / Double(rows), 100 * Double(flips) / Double(max(paired, 1))))
            }
            bucket = b; rows = 0; penSum = 0; penMax = 0; slideSum = 0; clamped = 0; flips = 0; paired = 0; frames = []
        }
        rows += 1; penSum += abs(pen); penMax = max(penMax, abs(pen)); slideSum += abs(slide); frames.insert(rowStatFrame)
        if abs(corr) < abs(slide) - 1e-12 { clamped += 1 }
        let key = ObjectIdentifier(a), stamp = rowStatFrame * 8
        if let last = lastSlide[key]?[v], abs(last.1) > 1e-6, abs(slide) > 1e-6 { paired += 1; if last.1 * slide < 0 { flips += 1 } }
        lastSlide[key, default: [:]][v] = (stamp, slide)
    }
}

let ceiling: [WindowObstacle] = channel > 0
    ? [WindowObstacle(id: 2, frame: BoardRect(x: -0.5, y: channel, width: display.width + 1, height: 1), layer: .normal, cornerRadius: 10 / 455.4)] : []
func snapshot(_ t: Double, _ windows: [WindowObstacle]) -> ObstacleSnapshot {
    ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: windows + ceiling)
}

func birth(_ shape: BalloonShape, _ p: Vector2) -> WorldCommand {
    .positionedBirth(shape: shape, color: .ice, decor: .none, placement: .init(position: p, layer: .normal,
        neckSoftnessDefault: settings.neckSoftnessDefault(for: shape.rawValue),
        sizeScale: settings.sizeScale(for: shape.rawValue), initialFill: 1))
}

// BS_HASH=1 (many, drag): FNV-1a over every published vertex bit pattern of every frame, and over the
// final checkpoint bytes (full double state), printed at the end (bit-identity checks of solver changes).
let traceHashOn = ProcessInfo.processInfo.environment["BS_HASH"] == "1"
var traceHash: UInt64 = 0xcbf29ce484222325, traceFrames = 0
func foldTrace(_ f: OwnedWorldFrame) {
    guard traceHashOn else { return }
    traceFrames += 1
    for b in f.metadata.balloons {
        traceHash = (traceHash ^ UInt64(b.id)) &* 0x100000001b3
        for v in b.vertices { traceHash = (traceHash ^ UInt64(v.x.bitPattern)) &* 0x100000001b3; traceHash = (traceHash ^ UInt64(v.y.bitPattern)) &* 0x100000001b3 }
    }
}
func printTraceHash(_ w: PhysicsWorld) {
    guard traceHashOn else { return }
    var h: UInt64 = 0xcbf29ce484222325
    if let data = try? w.captureOwnedCheckpoint() { for byte in data { h = (h ^ UInt64(byte)) &* 0x100000001b3 } }
    print(String(format: "trace hash: %d frames vertices %016llx checkpoint %016llx", traceFrames, traceHash, h))
}

var t = 0.0
// With BS_PRESS_SHAPE and a ceiling, births start under the ceiling (inside the corridor).
let birthY = pressShape != nil && channel > 0 ? channel * 0.5 : display.height * 0.5
var frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []),
    commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []),
    commands: [birth(pressShape ?? (donutInPress ? .donut : .heart), Vector2(x: display.maxX - 0.30, y: birthY)),
               birth(.round, Vector2(x: display.maxX - 0.85, y: birthY))]
        + (generalDonut && !donutInPress ? [birth(.donut, Vector2(x: 0.3, y: display.height * 0.5))] : []),
    substepsPerFrame: substeps)
world.setMaterialTailRowCandidateEnabled(true)

func bounds(_ p: [Vector2]) -> BoardRect {
    let xs = p.map(\.x), ys = p.map(\.y)
    return BoardRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
}
func inside(_ q: Vector2, _ poly: [Vector2]) -> Bool {
    var c = false, j = poly.count - 1
    for i in 0..<poly.count {
        let a = poly[i], b = poly[j]
        if (a.y > q.y) != (b.y > q.y), q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x { c.toggle() }
        j = i
    }
    return c
}
/// Area of the intersection of two outlines, by 1 mm raster.
func overlap(_ a: [Vector2], _ b: [Vector2]) -> Double {
    let ra = bounds(a), rb = bounds(b)
    let x0 = max(ra.minX, rb.minX), x1 = min(ra.maxX, rb.maxX), y0 = max(ra.minY, rb.minY), y1 = min(ra.maxY, rb.maxY)
    guard x1 > x0, y1 > y0 else { return 0 }
    let h = 0.001
    var n = 0
    var y = y0 + h / 2
    while y < y1 { var x = x0 + h / 2; while x < x1 { let q = Vector2(x: x, y: y); if inside(q, a) && inside(q, b) { n += 1 }; x += h }; y += h }
    return Double(n) * h * h
}

func outlines(_ f: OwnedWorldFrame) -> [(shape: BalloonShape, layer: BalloonLayer, outline: [Vector2])] {
    f.metadata.balloons.indices.filter { donutInPress || pressShape != nil || f.metadata.balloons[$0].shape != .donut }
        .map { i in (f.metadata.balloons[i].shape, f.metadata.balloons[i].layer, f.physicalBoundary(i)) }
}

func renderPNG(_ f: OwnedWorldFrame, window: BoardRect?, name: String) {
    let scale = 300.0, w = Int(display.width * scale), h = Int(display.height * scale)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    // Round joins: the app fills the outline without a stroke, so miter joins would draw needles it never shows.
    ctx.setLineJoin(.round)
    for c in ceiling {
        ctx.setFillColor(CGColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1))
        ctx.fill(CGRect(x: c.frame.x * scale, y: c.frame.y * scale, width: c.frame.width * scale, height: c.frame.height * scale))
    }
    if let win = window {
        ctx.setFillColor(CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1))
        ctx.fill(CGRect(x: win.x * scale, y: win.y * scale, width: win.width * scale, height: win.height * scale))
    }
    let colors: [CGColor] = [CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.45), CGColor(red: 0.2, green: 0.3, blue: 0.9, alpha: 0.45)]
    for (k, o) in outlines(f).enumerated() {
        ctx.beginPath()
        for (i, p) in o.outline.enumerated() {
            let q = CGPoint(x: p.x * scale, y: p.y * scale)
            if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) }
        }
        ctx.closePath()
        ctx.setFillColor(colors[k % 2]); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.setLineWidth(1.5)
        ctx.drawPath(using: .fillStroke)
    }
    guard let img = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}

// Settle without a window.
for _ in 0..<90 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
if args.count > 7 && args[7] == "feel" {
    // Drop and drag a single Round; same scenario as the 1.2.2 comparison probe.
    let ids = frame.metadata.balloons.map(\.id)
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [.removeBalloon(id: ids[0])] + (ids.count > 1 ? [.removeBalloon(id: ids[1])] : []), substepsPerFrame: substeps)
    for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [birth(.round, Vector2(x: 1.66, y: 1.6))], substepsPerFrame: substeps)
    func sample() -> FeelSample {
        let b = frame.metadata.balloons[0], o = b.vertices.prefix(b.loopSizes.first ?? b.vertices.count)
        let xs = o.map { Double($0.x) }, ys = o.map { Double($0.y) }
        return FeelSample(t: t, c: SIMD2(Double(b.centroid.x), Double(b.centroid.y)), h: ys.max()! - ys.min()!, w: xs.max()! - xs.min()!, ymin: ys.min()!)
    }
    // BS_FRAMES=<dir> BS_LABEL=<text>: one PNG per frame of the drop and drag (same layout as probe122).
    let env = ProcessInfo.processInfo.environment
    let feelFrames = env["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    var feelCSV = "t,phase,cx,cy,h,w,ymin,cursor\n", feelIndex = 0
    func record(_ phase: String, _ cursorX: Double?, _ cursorY: Double) {
        let s = sample(), b = frame.metadata.balloons[0], o = b.vertices.prefix(b.loopSizes.first ?? b.vertices.count)
        feelCSV += String(format: "%.4f,%@,%.5f,%.5f,%.5f,%.5f,%.5f,%@\n", s.t, phase, s.c.x, s.c.y, s.h, s.w, o.map { Double($0.y) }.min()!, cursorX.map { String(format: "%.5f", $0) } ?? "")
        guard let dir = feelFrames else { return }
        feelIndex += 1
        renderFeelFrame(dir: dir, index: feelIndex, label: env["BS_LABEL"] ?? "current", time: s.t, phase: phase, hw: s.h / s.w,
            loops: frame.metadata.balloons.map { b in (b.vertices.map { SIMD2(Double($0.x), Double($0.y)) }, b.loopSizes) },
            cursor: cursorX.map { SIMD2($0, cursorY) })
    }
    var drop: [FeelSample] = []
    // BS_DROP_FRAMES: frames between the drop and the grab (default 360).
    let dropFrames = Int(ProcessInfo.processInfo.environment["BS_DROP_FRAMES"] ?? "") ?? 360
    for _ in 0..<dropFrames { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps); drop.append(sample()); record("drop", nil, 0) }
    // The snapshot centroid is the vertex mean. On a mesh with a densely sampled neck it is
    // far from the body's area centroid (NC7 Round upright: ~0.1 m lower, near the knot),
    // so the default grab point and lag reference differ physically between meshes.
    func areaSample() -> FeelSample { let s = sample(); let b = frame.metadata.balloons[0]
        let o = b.vertices.prefix(b.loopSizes.first ?? b.vertices.count).map { SIMD2(Double($0.x), Double($0.y)) }
        return FeelSample(t: s.t, c: areaCentroid(o), h: s.h, w: s.w, ymin: s.ymin) }
    if env["BS_GRABJUMP"] != nil {
        // Grab-start jump: from one checkpoint, grab with a still cursor at several points, per grab
        // rule (BS_GRABJUMP_MODES, e.g. "0,1,1s,2"; "s" = grip per outline length). Reported: the held
        // point's offset from the click, grip spread and lower-third share, then area-centroid travel
        // and body-axis turn (vertex mean to area centroid) after the given frames.
        let saved = try world.captureOwnedCheckpoint()
        func v(_ p: SIMD2<Float>) -> Vector2 { Vector2(x: Double(p.x), y: Double(p.y)) }
        let r = frame.metadata.balloons[0], id = r.id
        // "Up" points from the knot side to the body: from the vertex mean (dense neck) through the area centroid.
        let ac = v(r.areaCentroid), upRaw = ac - v(r.centroid), up = upRaw * (1 / max(upRaw.length, 1e-9)), side = Vector2(x: -up.y, y: up.x)
        let outline = r.vertices.prefix(r.loopSizes.first ?? r.vertices.count).map(v)
        let proj = outline.map { ($0 - ac).dot(up) }, wid = outline.map { abs(($0 - ac).dot(side)) }
        let ymin = outline.map(\.y).min()!, hgt = outline.map(\.y).max()! - ymin
        let points: [(String, Vector2)] = [("vertex mean", v(r.centroid)), ("area centroid", ac),
            ("h 27%", Vector2(x: ac.x, y: ymin + 0.27 * hgt)), ("upper 60%", ac + up * (0.6 * proj.max()!)),
            ("side 60%", ac + side * (0.6 * wid.max()!))]
        let lowCut = proj.min()! + (proj.max()! - proj.min()!) / 3
        print(String(format: "grabjump: vertices %d, area centroid (%.4f, %.4f), vertex mean %.1f mm away, h/w %.3f",
            outline.count, ac.x, ac.y, (v(r.centroid) - ac).length * 1000, hgt / (outline.map(\.x).max()! - outline.map(\.x).min()!)))
        if let body = world.body(of: id) {
            let m = body.masses, latex = body.latexMassPerVertex, x = body.positions
            let mt = m.reduce(0, +), lt = latex.reduce(0, +)
            let com = zip(m, x).reduce(Vector2.zero) { $0 + $1.1 * $1.0 } * (1 / mt)
            let lcom = zip(latex, x).reduce(Vector2.zero) { $0 + $1.1 * $1.0 } * (1 / lt)
            print(String(format: "grabjump: mass %.2f g (latex %.2f g), mass centre %.1f mm from the area centroid (%.1f mm along the body axis), latex centre %.1f mm along the axis",
                mt * 1000, lt * 1000, (com - ac).length * 1000, (com - ac).dot(up) * 1000, (lcom - ac).dot(up) * 1000))
            var prev = [Int](repeating: -1, count: x.count)
            for i in x.indices where body.nextVertex[i] >= 0 && body.nextVertex[i] < x.count { prev[body.nextVertex[i]] = i }
            func centre(_ s: [Double]) -> Double { (zip(s, x).reduce(Vector2.zero) { $0 + $1.1 * $1.0 } * (1 / s.reduce(0, +)) - ac).dot(up) * 1000 }
            let restSkin = x.indices.map { 0.5 * (body.restEdgeLengths[$0] + (prev[$0] >= 0 ? body.restEdgeLengths[prev[$0]] : 0)) }
            let curSkin = x.indices.map { 0.5 * (x[$0].distance(to: x[body.nextVertex[$0]]) + (prev[$0] >= 0 ? x[$0].distance(to: x[prev[$0]]) : 0)) }
            print(String(format: "grabjump: centre along the axis from the area centroid, mm: per vertex %.1f, per rest length %.1f, per outline length %.1f, masses %.1f",
                centre(x.map { _ in 1 }), centre(restSkin), centre(curSkin), centre(m)))
        }
        let frames = [1, 3, 10, 60, 120], axis0 = up
        for token in (env["BS_GRABJUMP_MODES"] ?? "0,1,2").split(separator: ",") {
            PhysicsWorld.grabHoldsTouchedPoint = Int(token.prefix(1)) ?? 0
            PhysicsWorld.grabGripBySkinLength = token.hasSuffix("s")
            for (name, p) in points {
                let w = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
                    birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
                    selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
                w.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
                var f = try w.restoreOwnedCheckpoint(saved, obstacles: snapshot(t, []), assets: assets)
                w.setMaterialTailRowCandidateEnabled(true)
                guard let body = w.body(of: id) else { print("no body"); exit(1) }
                let t0 = DispatchTime.now().uptimeNanoseconds
                let grip: SoftAnchor = PhysicsWorld.grabHoldsTouchedPoint == 1
                    ? SoftAnchor.makeHolding(balloon: body, worldPoint: p, bySkinLength: PhysicsWorld.grabGripBySkinLength).anchor
                    : SoftAnchor.make(balloon: body, worldPoint: p,
                        bySkinLength: PhysicsWorld.grabHoldsTouchedPoint == 2 && PhysicsWorld.grabGripBySkinLength)
                let micros = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1000
                let held = grip.position(in: body)
                let ws = grip.weights.prefix(outline.count)
                let spread = 1 / ws.reduce(0) { $0 + $1 * $1 }
                let low = zip(ws, proj).reduce(0) { $0 + ($1.1 < lowCut ? $1.0 : 0) }
                var tt = t, travel: [Double] = [], turn: [Double] = [], offset1 = Double.nan
                for k in 1...frames.max()! {
                    tt += dt
                    f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []),
                        commands: k == 1 ? [.grabBegin(id: id, worldPoint: p)] : [], substepsPerFrame: substeps)
                    if k == 1, let g = w.grabDiagnostics() { offset1 = (g.anchor - p).length * 1000 }
                    if frames.contains(k), let b = f.metadata.balloons.first(where: { $0.id == id }) {
                        travel.append((v(b.areaCentroid) - ac).length * 1000)
                        let a = v(b.areaCentroid) - v(b.centroid)
                        turn.append(atan2(axis0.x * a.y - axis0.y * a.x, axis0.x * a.x + axis0.y * a.y) * 180 / .pi)
                    }
                }
                print(String(format: "grabjump mode %@ at %@: held point %.1f mm from click (%.1f after 1 frame), grip spread %.1f vertices, lower-third share %.2f, %.0f us | after %@ frames area centroid moved %@ mm, axis turned %@ deg",
                    String(token), name, (held - p).length * 1000, offset1, spread, low, micros, frames.description,
                    travel.map { String(format: "%.1f", $0) }.joined(separator: ","), turn.map { String(format: "%.1f", $0) }.joined(separator: ",")))
            }
        }
        exit(0)
    }
    let id = frame.metadata.balloons[0].id, vmeanStart = sample().c, areaStart = areaSample().c
    // BS_GRAB_AT=area: grab at the outline's area centroid instead of the vertex mean;
    // BS_GRAB_AT=h:<f>: at the area centroid's x, a fraction f of the outline height above its lowest point.
    let grabAt = ProcessInfo.processInfo.environment["BS_GRAB_AT"] ?? ""
    let start = grabAt == "area" ? areaStart
        : grabAt.hasPrefix("h:") ? SIMD2(areaStart.x, sample().ymin + (Double(grabAt.dropFirst(2)) ?? 0.5) * sample().h) : vmeanStart
    print(String(format: "grab: vertices %d, vertex mean (%.4f, %.4f), area centroid (%.4f, %.4f), grab at (%.4f, %.4f)",
        frame.metadata.balloons[0].vertices.count, vmeanStart.x, vmeanStart.y, areaStart.x, areaStart.y, start.x, start.y))
    var drag: [FeelSample] = [], cursor: [Double] = [], dragArea: [FeelSample] = []
    var x = start.x
    for k in 0..<(36 + 90 + 120) {
        var cmds: [WorldCommand] = []
        // BS_FEEL_NOSPIN=1: grab with "no spin while grabbed" (the hand-orientation hold acts during the drag).
        if k == 0 {
            var noSpin = settings; noSpin.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)
            cmds = (env["BS_FEEL_NOSPIN"] == "1" ? [.applySettings(noSpin)] : []) + [.grabBegin(id: id, worldPoint: Vector2(x: x, y: start.y))]
        }
        else if k < 36 { x += 1.0 * dt; cmds = [.grabMove(worldPoint: Vector2(x: x, y: start.y))] }
        else if k == 126 { cmds = [.grabEnd] }
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: cmds, substepsPerFrame: substeps)
        drag.append(sample()); dragArea.append(areaSample()); cursor.append(x); record(k < 126 ? "drag" : "release", k < 126 ? x : nil, start.y)
        if env["BS_GRAB_TRACE"] != nil, k < 60, k % 3 == 0 {
            let anchor = world.grabDiagnostics()?.anchor
            print(String(format: "grab k=%d lag %.1f mm (area centroid %.1f, anchor %.1f, %.1f mm) ymin %.1f mm h/w %.3f deformBrake %.3f penFade %.3f pressureGain %.3f force %.3f N",
                k, (x - drag.last!.c.x) * 1000, (x - dragArea.last!.c.x) * 1000, anchor.map { (x - $0.x) * 1000 } ?? .nan,
                anchor.map { (start.y - $0.y) * 1000 } ?? .nan, drag.last!.ymin * 1000, drag.last!.h / drag.last!.w,
                PhysicsWorld.diagnosticGrabDeformBrake,
                PhysicsWorld.diagnosticGrabPenFade, world.diagnosticPressureGrabGain, PhysicsWorld.diagnosticGrabForce))
        }
    }
    if let path = env["BS_FEEL_CSV"] { try feelCSV.write(toFile: path, atomically: true, encoding: .utf8) }
    feelReport("current", drop: drop, drag: drag, cursor: cursor, moveEnd: 36, release: 126)
    feelDragLine("current area-centroid", drag: dragArea, cursor: cursor, moveEnd: 36, release: 126)
    exit(0)
}
/// Per-body summary read from checkpoint bytes: id, shape, colour, decor, layer, tied,
/// per-chamber moles, water volume and the saved outline centroid.
func checkpointSummary(_ data: Data) -> [String] {
    guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let bodies = top["bodies"] as? [[String: Any]] else { return ["unreadable checkpoint"] }
    return bodies.map { b in
        func inner(_ key: String) -> [String: Any] {
            guard let s = b[key] as? String, let d = Data(base64Encoded: s) else { return [:] }
            return (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
        let gas = inner("gas"), body = inner("body")
        let mixtures = (gas["mixtures"] as? [[String: Any]]) ?? []
        let moles = mixtures.map { m in ((m["moles"] as? [Double]) ?? []).map { String(format: "%.6g", $0) }.joined(separator: "/") }
        let water = mixtures.map { ($0["liquidVolume"] as? Double) ?? 0 }.reduce(0, +)
        let pts: [(Double, Double)] = ((body["positions"] as? [Any]) ?? []).compactMap { p in
            if let d = p as? [String: Double] { return (d["x"] ?? 0, d["y"] ?? 0) }
            if let a = p as? [Double], a.count == 2 { return (a[0], a[1]) }
            return nil }
        let cx = pts.map(\.0).reduce(0, +) / Double(max(pts.count, 1)), cy = pts.map(\.1).reduce(0, +) / Double(max(pts.count, 1))
        let route = ((b["construction"] as? [String: Any])?["donutRoute"] as? String) ?? "-"
        return String(format: "id %@ %@ colour %@ decor %@ layer %@ route %@ tied %@ vertices %d centroid (%.4f, %.4f) moles [%@] species %@ water %.6g m3",
            "\(b["id"] ?? "?")", "\(b["shape"] ?? "?")", "\(b["color"] ?? "?")", "\(b["decor"] ?? "?")", "\(b["layer"] ?? "?")", route,
            "\(body["tied"] ?? "?")", pts.count, cx, cy, moles.joined(separator: " | "), "\(gas["speciesIDs"] ?? "-")", water)
    }
}
func appLikeWorld() -> PhysicsWorld {
    let w = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
        birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
        selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
    w.transactionalFrames = true; w.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
    return w
}
/// Outer loop of a published outline, in metres.
func outerLoop(_ b: BalloonSnapshot) -> [Vector2] {
    b.vertices.prefix(b.loopSizes.first ?? b.vertices.count).map { Vector2(x: Double($0.x), y: Double($0.y)) }
}
/// Area of an outline inside a rectangle, by 1 mm raster.
func overlapRect(_ a: [Vector2], _ r: BoardRect) -> Double {
    let ra = bounds(a)
    let x0 = max(ra.minX, r.minX), x1 = min(ra.maxX, r.maxX), y0 = max(ra.minY, r.minY), y1 = min(ra.maxY, r.maxY)
    guard x1 > x0, y1 > y0 else { return 0 }
    let h = 0.001
    var n = 0, y = y0 + h / 2
    while y < y1 { var x = x0 + h / 2; while x < x1 { if inside(Vector2(x: x, y: y), a) { n += 1 }; x += h }; y += h }
    return Double(n) * h * h
}
/// Deepest outline point inside a rectangle (m; 0 when none is inside).
func depthInRect(_ a: [Vector2], _ r: BoardRect) -> Double {
    max(a.map { min($0.x - r.minX, r.maxX - $0.x, $0.y - r.minY, r.maxY - $0.y) }.max() ?? 0, 0)
}
/// Farthest outline point beyond a display's edges (m; 0 when all are inside).
func beyondEdges(_ a: [Vector2], _ r: BoardRect) -> Double {
    a.map { max(r.minX - $0.x, $0.x - r.maxX, r.minY - $0.y, $0.y - r.maxY, 0) }.max() ?? 0
}
let catalogFamilies: [BalloonShape] = [.round, .heart, .bunny, .notes, .rabbitCookie, .treble, .donut]
if args.count > 7 && args[7] == "birthfit" {
    // Birth fit on the spawnPosition route (raw .addBalloon: the app's Donut births, and every
    // birth on a plain Core world). Per family a fresh app-like world with the app's catalog,
    // normal-layer windows whose edges lie just above and below free bands, and the display's
    // top edge free in the top-right corner. BS_FIT_N births (default 12), one per frame with no
    // time step, so each outline is measured exactly as placed, before any contact acts: overlap
    // with windows (area, deepest point), with earlier balloons (area), beyond the display. Then
    // one 1/60 s frame (each balloon's largest vertex move: the correction a bad birth gets) and
    // 2 s more (balloons sent off the normal layer by the birth watch, refused frames).
    // BS_KNOBS=spawnbox=0 puts the vertex mean on the checked box centre (the old placement).
    // BS_FIT_CSV=<file> writes one row per birth.
    let env = ProcessInfo.processInfo.environment
    let perFamily = Int(env["BS_FIT_N"] ?? "") ?? 12
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    let families = env["BS_FIT_FAMILIES"].map { $0.split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) } } ?? catalogFamilies
    let fitWindows: [WindowObstacle] = [
        WindowObstacle(id: 21, frame: BoardRect(x: -0.2, y: 1.45, width: 2.4, height: 1.0)),   // top left: free band under it
        WindowObstacle(id: 22, frame: BoardRect(x: 1.1, y: -0.2, width: 2.42, height: 0.55)),  // bottom right: free space over it
        WindowObstacle(id: 23, frame: BoardRect(x: 0.5, y: 0.75, width: 1.0, height: 0.3)),    // shelf
        WindowObstacle(id: 24, frame: BoardRect(x: 2.4, y: 1.0, width: 0.6, height: 0.35))]    // right shelf; display top free above it
    func fitSnapshot(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: fitWindows)
    }
    var csv = "family,birth,layer,box_minus_mean_x_mm,box_minus_mean_y_mm,height_mm,window_overlap_cm2,window_depth_mm,balloon_overlap_cm2,boxes_meeting,beyond_display_mm,first_frame_move_mm\n"
    var totals = (births: 0, win: 0, other: 0, edge: 0)
    for shape in families {
        let w = appLikeWorld()
        var tt = 0.0
        var f = try w.stepOwned(realElapsed: 0, obstacles: fitSnapshot(tt), commands: catalog.map { .registerMesh($0) }, substepsPerFrame: substeps)
        w.setMaterialTailRowCandidateEnabled(true)
        var rows: [(win: Double, depth: Double, other: Double, edge: Double, dx: Double, dy: Double, h: Double, layer: String, boxHits: Int)] = []
        var disc = ""
        for k in 0..<perFamily {
            do {
                f = try w.stepOwned(realElapsed: 0, obstacles: fitSnapshot(tt),
                    commands: [.addBalloon(shape: shape, color: .ice, count: 1)], substepsPerFrame: substeps)
            } catch { print("birthfit \(shape.rawValue) birth \(k) refused: \(error)"); break }
            guard f.metadata.balloons.count == k + 1, let newest = f.metadata.balloons.max(by: { $0.id < $1.id }) else {
                print("birthfit \(shape.rawValue) birth \(k): not born"); break
            }
            let o = outerLoop(newest), box = bounds(o)
            let mean = Vector2(x: Double(newest.centroid.x), y: Double(newest.centroid.y))
            let others = f.metadata.balloons.filter { $0.id != newest.id && $0.layer == .normal }.map(outerLoop)
            // Earlier balloons whose box meets this box (shrunk 1 mm): the search found no free spot
            // and kept only clear of windows (spawnPosition's window-clear fallback).
            let inner = BoardRect(x: box.x + 0.001, y: box.y + 0.001, width: box.width - 0.002, height: box.height - 0.002)
            rows.append((win: fitWindows.map { overlapRect(o, $0.frame) }.reduce(0, +),
                         depth: fitWindows.map { depthInRect(o, $0.frame) }.max() ?? 0,
                         other: others.filter { bounds($0).intersects(box) }.map { overlap(o, $0) }.reduce(0, +),
                         edge: beyondEdges(o, display), dx: box.center.x - mean.x, dy: box.center.y - mean.y,
                         h: box.height, layer: newest.layer.rawValue, boxHits: others.filter { bounds($0).intersects(inner) }.count))
            if k == 0 {
                // The L3 wall disc for this shape as born: radius of the equal-area disc (outline minus
                // holes) and how far the outline reaches below/above the vertex mean and the area centroid.
                var area = 0.0, start = 0
                for (j, size) in (newest.loopSizes.isEmpty ? [newest.vertices.count] : newest.loopSizes).enumerated() {
                    var a = 0.0
                    for i in 0..<size {
                        let p = newest.vertices[start + i], q = newest.vertices[start + (i + 1) % size]
                        a += Double(p.x) * Double(q.y) - Double(q.x) * Double(p.y)
                    }
                    area += (j == 0 ? 1 : -1) * abs(a) / 2; start += size
                }
                let r = (area / .pi).squareRoot(), ac = Double(newest.areaCentroid.y)
                disc = String(format: "; L3 disc radius %.0f mm, outline below/above vertex mean %.0f/%.0f mm, below/above area centroid %.0f/%.0f mm (area centroid %.0f mm above the mean)",
                              r * 1000, (mean.y - box.minY) * 1000, (box.maxY - mean.y) * 1000, (ac - box.minY) * 1000, (box.maxY - ac) * 1000, (ac - mean.y) * 1000)
            }
        }
        let placed = f.metadata.balloons.map(\.vertices)
        var moves: [Double] = Array(repeating: .nan, count: placed.count)
        var refused = 0
        do {
            tt += dt
            f = try w.stepOwned(realElapsed: dt, obstacles: fitSnapshot(tt), commands: [], substepsPerFrame: substeps)
            let current = f.metadata.balloons.map(\.vertices)
            moves = zip(placed, current).map { before, after in
                guard before.count == after.count else { return .nan }
                let distances: [Float] = zip(before, after).map { simd_distance($0, $1) }
                return Double(distances.max() ?? 0)
            }
            for _ in 0..<120 {
                tt += dt
                f = try w.stepOwned(realElapsed: dt, obstacles: fitSnapshot(tt), commands: [], substepsPerFrame: substeps)
            }
        } catch { refused += 1; print("birthfit \(shape.rawValue): frame refused \(error)") }
        for (k, r) in rows.enumerated() {
            csv += String(format: "%@,%d,%@,%.2f,%.2f,%.1f,%.3f,%.2f,%.3f,%d,%.2f,%.2f\n", shape.rawValue, k, r.layer, r.dx * 1000, r.dy * 1000,
                          r.h * 1000, r.win * 1e4, r.depth * 1000, r.other * 1e4, r.boxHits, r.edge * 1000, k < moves.count ? moves[k] * 1000 : .nan)
        }
        let win = rows.filter { $0.depth > 0.0005 }, other = rows.filter { $0.other > 0.5e-4 }, edge = rows.filter { $0.edge > 0.0005 }
        totals.births += rows.count; totals.win += win.count; totals.other += other.count; totals.edge += edge.count
        let finite = moves.filter(\.isFinite)
        print(String(format: "birthfit %@: %d births; box centre minus vertex mean (%.1f, %.1f) mm = %.1f%% of height %.0f mm; into windows %d (total %.1f cm2, deepest %.1f mm); into earlier balloons %d (total %.1f cm2, largest %.1f cm2; %d of them with boxes meeting: no free spot); beyond display %d (farthest %.1f mm); first frame largest vertex move %.1f mm, %d over 5 mm; after 2 s off the normal layer %d; refused %d",
            shape.rawValue, rows.count, (rows.first?.dx ?? 0) * 1000, (rows.first?.dy ?? 0) * 1000, (rows.first.map { $0.dy / $0.h } ?? 0) * 100, (rows.first?.h ?? 0) * 1000,
            win.count, win.map(\.win).reduce(0, +) * 1e4, (win.map(\.depth).max() ?? 0) * 1000,
            other.count, other.map(\.other).reduce(0, +) * 1e4, (other.map(\.other).max() ?? 0) * 1e4, other.filter { $0.boxHits > 0 }.count,
            edge.count, (edge.map(\.edge).max() ?? 0) * 1000, (finite.max() ?? 0) * 1000, finite.filter { $0 > 0.005 }.count,
            f.metadata.balloons.filter { $0.layer != .normal }.count, refused) + disc)
    }
    print("birthfit total: \(totals.births) births, into windows \(totals.win), into earlier balloons \(totals.other), beyond display \(totals.edge)")
    if let path = env["BS_FIT_CSV"] { try csv.write(toFile: path, atomically: true, encoding: .utf8) }
    exit(0)
}
if args.count > 7 && args[7] == "l3crowd" {
    // L3 (an overcrowded layer: its balloons' standard area is over 70% of the display area, so
    // walls and windows push each balloon out as a rigid disc). A BS_L3_W x BS_L3_H display
    // (default 2.4 x 0.75 m) with one normal-layer window block on the floor (BS_L3_GAS=helium:
    // from the ceiling, every balloon switched to helium after birth), BS_L3_N mixed raw births
    // (default 26; they overlap where they must), BS_L3_SECONDS (default 8). Reports the frames
    // with L3 active; over the last 2 s how far outlines reach beyond the display edges and into
    // the window; at the end the gap between the balloons resting directly on the floor (helium:
    // ceiling) or the block and that support. BS_KNOBS=l3centre=0 is the old vertex-mean disc,
    // 1 the area-centroid disc.
    let env = ProcessInfo.processInfo.environment
    let count = Int(env["BS_L3_N"] ?? "") ?? 26
    let seconds = Double(env["BS_L3_SECONDS"] ?? "") ?? 8
    let helium = env["BS_L3_GAS"] == "helium"
    let small = BoardRect(x: 0, y: 0, width: Double(env["BS_L3_W"] ?? "") ?? 2.4, height: Double(env["BS_L3_H"] ?? "") ?? 0.75)
    let block = WindowObstacle(id: 31, frame: helium ? BoardRect(x: small.width / 2 - 0.2, y: small.maxY - 0.25, width: 0.4, height: 0.45)
                                                     : BoardRect(x: small.width / 2 - 0.2, y: -0.2, width: 0.4, height: 0.45))
    func l3Snapshot(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: small)], windows: [block])
    }
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    var crowd = settings; crowd.maxBalloonCount = max(crowd.maxBalloonCount, count)
    let w = appLikeWorld()
    var tt = 0.0
    var f = try w.stepOwned(realElapsed: 0, obstacles: l3Snapshot(0), commands: catalog.map { .registerMesh($0) } + [.applySettings(crowd)], substepsPerFrame: substeps)
    w.setMaterialTailRowCandidateEnabled(true)
    for k in 0..<count {
        f = try w.stepOwned(realElapsed: 0, obstacles: l3Snapshot(0),
            commands: [.addBalloon(shape: catalogFamilies[k % catalogFamilies.count], color: .ice, count: 1)], substepsPerFrame: substeps)
    }
    if helium {
        f = try w.stepOwned(realElapsed: 0, obstacles: l3Snapshot(0),
            commands: f.metadata.balloons.map { .setGas(id: $0.id, species: .helium) }, substepsPerFrame: substeps)
    }
    let outlineArea = f.metadata.balloons.map { b -> Double in
        let o = outerLoop(b); var a = 0.0
        for i in o.indices { let p = o[i], q = o[(i + 1) % o.count]; a += p.x * q.y - q.x * p.y }
        return abs(a) / 2 }.reduce(0, +)
    // The on-screen part of the window block (the part a balloon can reach).
    let visibleBlock = BoardRect(x: block.frame.minX, y: max(block.frame.minY, small.minY), width: block.frame.width,
                                 height: min(block.frame.maxY, small.maxY) - max(block.frame.minY, small.minY))
    let frames = Int(seconds / dt), tail = Int(2 / dt)
    var l3Frames = 0, refused = 0, tailEdge: [Double] = [], tailWindow: [Double] = [], tailJump = 0.0
    var lastArea = f.metadata.balloons.map(\.areaCentroid)
    for k in 1...frames {
        tt += dt
        do { f = try w.stepOwned(realElapsed: dt, obstacles: l3Snapshot(tt), commands: [], substepsPerFrame: substeps) }
        catch {
            refused += 1
            let r = w.recoverRefusedFrame(realElapsed: dt, obstacles: l3Snapshot(tt), commands: [], substepsPerFrame: substeps)
            if let g = r.frame { f = g } else { continue }
        }
        if w.l3ActiveLayers.contains(.normal) { l3Frames += 1 }
        if k > frames - tail {
            let normal = f.metadata.balloons.filter { $0.layer == .normal }
            tailEdge.append(normal.map { beyondEdges(outerLoop($0), small) }.max() ?? 0)
            tailWindow.append(normal.map { depthInRect(outerLoop($0), visibleBlock) }.max() ?? 0)
            if lastArea.count == f.metadata.balloons.count {
                tailJump = max(tailJump, zip(lastArea, f.metadata.balloons.map(\.areaCentroid)).map { Double(simd_distance($0, $1)) }.max() ?? 0)
            }
        }
        lastArea = f.metadata.balloons.map(\.areaCentroid)
    }
    // Balloons with nothing between them and the floor (helium: the ceiling) or the window block:
    // the gap between their lowest (highest) outline point and that support, when under 0.25 m.
    // A gap that stays open is the disc holding the balloon off the support.
    let normal = f.metadata.balloons.filter { $0.layer == .normal }
    let boxes = normal.map { bounds(outerLoop($0)) }
    var onEdge: [(gap: Double, shape: String)] = [], onBlock: [(gap: Double, shape: String)] = []
    for (i, b) in normal.enumerated() {
        let box = boxes[i]
        let overBlock = box.maxX > visibleBlock.minX && box.minX < visibleBlock.maxX
        let support = helium ? (overBlock ? visibleBlock.minY : small.maxY) : (overBlock ? visibleBlock.maxY : small.minY)
        let between = boxes.indices.contains { j in
            j != i && boxes[j].maxX > box.minX + 0.01 && boxes[j].minX < box.maxX - 0.01
                && (helium ? boxes[j].minY >= box.maxY - 0.02 : boxes[j].maxY <= box.minY + 0.02)
        }
        let gap = helium ? support - box.maxY : box.minY - support
        guard !between, gap < 0.25 else { continue }
        if overBlock { onBlock.append((gap, b.shape.rawValue)) } else { onEdge.append((gap, b.shape.rawValue)) }
    }
    func mm(_ v: [Double]) -> String { v.isEmpty ? "-" : String(format: "mean %.1f, min %.1f, max %.1f mm", v.reduce(0, +) / Double(v.count) * 1000, v.min()! * 1000, v.max()! * 1000) }
    func list(_ v: [(gap: Double, shape: String)]) -> String { v.map { String(format: "%@ %.0f", $0.shape, $0.gap * 1000) }.joined(separator: ", ") }
    print(String(format: "l3crowd %@ disc centre %d: %d balloons (%d normal layer) on %.2f x %.2f m, outline area %.2f of the display, L3 active %d/%d frames, refused %d",
        helium ? "helium" : "air", PhysicsWorld.l3DiscCentre, f.metadata.balloons.count, normal.count, small.width, small.height,
        outlineArea / (small.width * small.height), l3Frames, frames, refused))
    print("  last 2 s, farthest outline point beyond the display edges per frame: \(mm(tailEdge)); deepest into the window: \(mm(tailWindow)); largest per-frame area-centroid move \(String(format: "%.2f", tailJump * 1000)) mm")
    print("  at end, directly on the \(helium ? "ceiling" : "floor") (n=\(onEdge.count)) gap \(mm(onEdge.map(\.gap))) [\(list(onEdge))]")
    print("  at end, directly on the window block (n=\(onBlock.count)) gap \(mm(onBlock.map(\.gap))) [\(list(onBlock))]")
    exit(0)
}
if args.count > 7 && args[7] == "fixturerestore" {
    // Restore every saved fixture (<out-dir>/fixtures/*.ckpt) into an app-like world
    // with the general Donut registered, run 60 frames, and re-save.
    let dir = out.appendingPathComponent("fixtures", isDirectory: true)
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "ckpt" }.sorted { $0.path < $1.path }
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    for file in files {
        let saved = try Data(contentsOf: file)
        print("\(file.lastPathComponent): saved")
        checkpointSummary(saved).forEach { print("  ", $0) }
        do {
            let b = appLikeWorld()
            var g = try b.restoreOwnedCheckpoint(saved, obstacles: snapshot(1, []), assets: catalog)
            print("  restored:", g.metadata.balloons.map { String(format: "%d %@ moles %.6g fill %.4f centroid (%.4f, %.4f)", $0.id, $0.shape.rawValue, $0.totalMoles, $0.fillRatio, $0.centroid.x, $0.centroid.y) })
            for k in 0..<60 { g = try b.stepOwned(realElapsed: dt, obstacles: snapshot(1 + Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
            print("  after 60 frames:", g.metadata.balloons.map { String(format: "%d %@ moles %.6g fill %.4f centroid (%.4f, %.4f)", $0.id, $0.shape.rawValue, $0.totalMoles, $0.fillRatio, $0.centroid.x, $0.centroid.y) })
            let again = try b.captureOwnedCheckpoint()
            print("  re-saved:"); checkpointSummary(again).forEach { print("  ", $0) }
            let c = appLikeWorld()
            _ = try c.restoreOwnedCheckpoint(again, obstacles: snapshot(2, []), assets: catalog)
            let n = try c.stepOwned(realElapsed: 0, obstacles: snapshot(2, []), commands: [birth(.donut, Vector2(x: 0.6, y: 1.0))], substepsPerFrame: substeps)
            print("  re-saved file restores; new Donut after restore ok (\(n.metadata.balloons.count) bodies)")
        } catch { print("  FAILED \(error)") }
    }
    exit(0)
}
// "donutfixture" (removed with the dedicated Donut recipe) wrote the recipe-era
// fixture <out-dir>/fixtures/recipe-donut-dry.ckpt that "fixturerestore" reads.
if args.count > 7 && args[7] == "donutsave" {
    // Save/restore a general Donut and a Round in an app-like world (recipe-era
    // Donut saves: see "fixturerestore").
    let general = try generalDonutAsset()
    let catalog = assets.filter { $0.shape != "donut" } + [general]
    do {
        let a = appLikeWorld()
        _ = try a.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: catalog.map { .registerMesh($0) }, substepsPerFrame: substeps)
        var f = try a.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: [birth(.donut, Vector2(x: 1.6, y: 1.0)), birth(.round, Vector2(x: 2.4, y: 1.0))], substepsPerFrame: substeps)
        for k in 0..<60 { f = try a.stepOwned(realElapsed: dt, obstacles: snapshot(Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
        let saved = try a.captureOwnedCheckpoint()
        let b = appLikeWorld()
        var g = try b.restoreOwnedCheckpoint(saved, obstacles: snapshot(1, []), assets: catalog)
        for k in 0..<30 { g = try b.stepOwned(realElapsed: dt, obstacles: snapshot(1 + Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
        let n = try b.stepOwned(realElapsed: 0, obstacles: snapshot(2, []), commands: [birth(.donut, Vector2(x: 0.6, y: 1.0))], substepsPerFrame: substeps)
        print("general Donut: saved \(saved.count) bytes, restored \(g.metadata.balloons.map(\.shape.rawValue)), new Donut after restore ok (\(n.metadata.balloons.count) bodies)")
    } catch { print("general Donut: FAILED \(error)") }
    exit(0)
}
if args.count > 7 && args[7] == "sleepwake" {
    // Idle-sleep wake rules on the live route: Round, Heart, Bunny resting apart on the floor.
    // Each stage waits until all three sleep, then wakes them in one way and reports which woke,
    // the largest per-frame vertex move of a woken balloon that nothing touched (pop), and the
    // Round/Heart outline overlap while the dragged Round is pushed into the sleeping Heart.
    // BS_SLEEP_OFF=1: the same stages with sleep disabled (each wait is a fixed 10 s), for comparison.
    let sleepOff = ProcessInfo.processInfo.environment["BS_SLEEP_OFF"] == "1"
    var swSettings = settings; if sleepOff { swSettings.balloonSleepOptions = BalloonSleepOptions(enabled: false) }
    let w = appLikeWorld(); w.setMaterialTailRowCandidateEnabled(true)
    var tt = 0.0, f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: assets.map { .registerMesh($0) } + [.applySettings(swSettings)], substepsPerFrame: substeps)
    f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: [birth(.round, Vector2(x: 0.7, y: 0.4)),
        birth(.heart, Vector2(x: 1.35, y: 0.4)), birth(.bunny, Vector2(x: 2.4, y: 0.4))], substepsPerFrame: substeps)
    var windows: [WindowObstacle] = []
    var cost = (asleep: 0.0, nAsleep: 0, awake: 0.0, nAwake: 0)
    func step(_ cmds: [WorldCommand] = []) throws {
        tt += dt
        let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, windows), commands: cmds, substepsPerFrame: substeps)
        let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e6
        if w.sleepingBalloonIDs.count == f.metadata.balloons.count { cost.asleep += ms; cost.nAsleep += 1 } else if w.sleepingBalloonIDs.isEmpty { cost.awake += ms; cost.nAwake += 1 }
    }
    func pose() -> [BalloonID: [SIMD2<Float>]] { Dictionary(uniqueKeysWithValues: f.metadata.balloons.map { ($0.id, $0.vertices) }) }
    func shapeID(_ s: BalloonShape) -> BalloonID { f.metadata.balloons.first { $0.shape == s }!.id }
    func waitAllAsleep(_ label: String) throws {
        var k = 0
        while (sleepOff ? k < 600 : w.sleepingBalloonIDs.count < f.metadata.balloons.count) && k < 60 * 40 { try step(); k += 1 }
        print(String(format: "%@: all %d asleep after %.1f s", label, w.sleepingBalloonIDs.count, Double(k) * dt))
        let p0 = pose(); for _ in 0..<30 { try step() }
        let moved = zip(p0.keys.sorted(), p0.keys.sorted().map { id in zip(p0[id]!, pose()[id]!).map { simd_distance($0, $1) }.max()! }).map { $0.1 }
        print("  asleep 30 frames: max vertex move \(moved.map { String(format: "%.6f", $0) }) m (exact pose kept if 0)")
    }
    // Woken balloons over `frames` frames after `cmds`: largest per-frame vertex move per balloon (mm).
    // BS_WAKETRACE=<family>: per frame, that balloon's largest vertex move (mm), its vertex, the
    // move left after the best rigid fit (shape only), the 2nd-largest vertex move and the mean move.
    // BS_WAKEDUMP=<family>:<f0>-<f1>[:v1/v2...]: per substep and solver stage of that balloon in the
    // window stages, the largest vertex move since the previous stage (frame k counts from the stage).
    typealias P = SIMD2<Double>
    let env = ProcessInfo.processInfo.environment
    let traceShape = env["BS_WAKETRACE"]
    var wakeStageFrame = -1
    if let spec = env["BS_WAKEDUMP"]?.split(separator: ":").map(String.init), spec.count >= 2 {
        let fr = spec[1].split(separator: "-").compactMap { Int($0) }
        let watch = spec.count > 2 ? spec[2].split(separator: "/").compactMap { Int($0) } : []
        let f0 = fr.first ?? 0, f1 = fr.last ?? Int.max
        var prev: [Vector2] = []
        SoftBalloon.diagnosticAnyStageHook = { name, body in
            guard wakeStageFrame >= f0, wakeStageFrame <= f1,
                  let id = f.metadata.balloons.first(where: { $0.shape.rawValue == spec[0] })?.id, w.body(of: id) === body else { return }
            let x = body.positions
            if name == "0外力" { prev = x; print("wakedump f\(wakeStageFrame) substep"); return }
            guard prev.count == x.count else { prev = x; return }
            var best = 0.0, bi = -1
            for i in x.indices { let d = x[i].distance(to: prev[i]); if d > best { best = d; bi = i } }
            var line = String(format: "wakedump f%d %@ max %.2f mm @v%d", wakeStageFrame, name, best * 1000, bi)
            for wv in watch where wv < x.count { let d = x[wv] - prev[wv]; line += String(format: " v%d(%.2f,%.2f)", wv, d.x * 1000, d.y * 1000) }
            if name == "8终" {
                let v = body.velocities; var vb = 0.0, vi = -1
                for i in v.indices where v[i].length > vb { vb = v[i].length; vi = i }
                line += String(format: " | maxv %.3f m/s @v%d", vb, vi)
                for wv in watch where wv < x.count { line += String(format: " v%d v=(%.3f,%.3f)", wv, v[wv].x, v[wv].y) }
            }
            print(line); prev = x
        }
    }
    func wakeReport(_ label: String, _ cmds: [WorldCommand], frames: Int = 60) throws {
        let before = Set(w.sleepingBalloonIDs)
        let traced = label.hasPrefix(env["BS_WAKESTAGE"] ?? "window")
        if traced { wakeStageFrame = 0 }
        defer { wakeStageFrame = -1 }
        var last = pose(); try step(cmds)
        let woke = before.subtracting(w.sleepingBalloonIDs).sorted()
        var peak: [BalloonID: Float] = [:]
        for k in 0..<frames {
            let now = pose()
            for id in now.keys { if let a = last[id], a.count == now[id]!.count { peak[id] = max(peak[id] ?? 0, zip(a, now[id]!).map { simd_distance($0, $1) }.max()!) } }
            if traced, let ts = traceShape, let b = f.metadata.balloons.first(where: { $0.shape.rawValue == ts }), let a = last[b.id], a.count == b.vertices.count {
                let d = zip(a, b.vertices).map { simd_distance($0, $1) }
                let order = d.indices.sorted { d[$0] > d[$1] }
                // Shape-only: best rigid fit of the previous pose onto this one.
                let p = a.map { P(Double($0.x), Double($0.y)) }, o = b.vertices.map { P(Double($0.x), Double($0.y)) }
                let cp = p.reduce(P(0, 0), +) / Double(p.count), co = o.reduce(P(0, 0), +) / Double(o.count)
                var sxy = 0.0, sdot = 0.0
                for i in o.indices { let u = p[i] - cp, v = o[i] - co; sdot += simd_dot(u, v); sxy += u.x * v.y - u.y * v.x }
                let th = atan2(sxy, sdot), c = cos(th), s = sin(th)
                let shape = o.indices.map { i -> Double in let u = p[i] - cp; return simd_distance(P(c * u.x - s * u.y, s * u.x + c * u.y) + co, o[i]) }.max()!
                print(String(format: "  trace %@ f%d max %.2f mm @v%d (%.3f,%.3f)  2nd %.2f @v%d  shape %.2f  mean %.2f  centroid dy %.2f", label, k, d[order[0]] * 1000, order[0],
                    b.vertices[order[0]].x, b.vertices[order[0]].y, d[order[1]] * 1000, order[1], shape * 1000, d.reduce(0, +) / Float(d.count) * 1000, (co.y - cp.y) * 1000))
            }
            last = now; if k < frames - 1 { if traced { wakeStageFrame = k + 1 }; try step() }
        }
        let names = f.metadata.balloons.map { b in "\(b.shape.rawValue)\(woke.contains(b.id) ? "(woke)" : "") \(String(format: "%.3f", (peak[b.id] ?? 0) * 1000)) mm" }
        print("\(label): woke \(woke.count)/\(before.count); per-frame max vertex move over \(frames) frames: \(names.joined(separator: ", "))")
    }
    for _ in 0..<60 { try step() }
    try waitAllAsleep("settle")
    print(String(format: "  cost all asleep %.3f ms/frame (%d frames), all awake %.3f ms/frame (%d frames)",
        cost.asleep / Double(max(cost.nAsleep, 1)), cost.nAsleep, cost.awake / Double(max(cost.nAwake, 1)), cost.nAwake))
    // 1. Settings re-applied unchanged: everyone wakes; nothing should move (no pop).
    try wakeReport("applySettings (unchanged)", [.applySettings(swSettings)])
    try waitAllAsleep("after settings")
    // 2. Selection (a command naming the Heart only).
    try wakeReport("selectionChanged(Heart)", [.selectionChanged(ids: [shapeID(.heart)])])
    try waitAllAsleep("after selection")
    // 3. Grab the Round and push it into the sleeping Heart (1 m/s), hold 1 s, release.
    do {
        let r = shapeID(.round), h = shapeID(.heart)
        let rb = f.metadata.balloons.first { $0.id == r }!, c = rb.centroid
        var x = Double(c.x); let y = Double(c.y) + 0.02
        var peakOverlap = 0.0, heartWokeAt = -1, frames = 0
        func ov() -> Double {
            let o = outlines(f); guard let a = f.metadata.balloons.firstIndex(where: { $0.id == r }), let b = f.metadata.balloons.firstIndex(where: { $0.id == h }) else { return 0 }
            return overlap(o[a].outline, o[b].outline)
        }
        try step([.grabBegin(id: r, worldPoint: Vector2(x: x, y: Double(c.y)))])
        for k in 0..<120 {
            if k < 60 { x += 1.0 * dt }
            try step([.grabMove(worldPoint: Vector2(x: x, y: y))]); frames += 1
            if heartWokeAt < 0 && !w.sleepingBalloonIDs.contains(h) { heartWokeAt = frames }
            peakOverlap = max(peakOverlap, ov())
        }
        try step([.grabEnd])
        for _ in 0..<60 { try step(); peakOverlap = max(peakOverlap, ov()) }
        print(String(format: "grab Round into sleeping Heart: Heart woke at frame %d, Bunny asleep %@, peak Round/Heart overlap %.1f pt2", heartWokeAt,
            w.sleepingBalloonIDs.contains(shapeID(.bunny)) ? "yes" : "no", peakOverlap * pointsPerMeter * pointsPerMeter))
    }
    try waitAllAsleep("after push")
    // 4. A window appears over the Bunny's top half (it is pushed down), then leaves.
    do {
        let b = f.metadata.balloons.first { $0.shape == .bunny }!
        let xs = b.vertices.map { Double($0.x) }, ys = b.vertices.map { Double($0.y) }
        windows = [WindowObstacle(id: 21, frame: BoardRect(x: xs.min()! - 0.05, y: ys.max()! - 0.03, width: xs.max()! - xs.min()! + 0.1, height: 0.5), layer: .normal, cornerRadius: 10 / 455.4)]
        try wakeReport("window appears on Bunny", [], frames: 30)
        windows = []
        try wakeReport("window gone", [], frames: 30)
    }
    try waitAllAsleep("after window")
    // 5. Inflate the Heart once.
    try wakeReport("inflate(Heart, once)", [.inflate(id: shapeID(.heart), mode: .once, cursor: nil)])
    try waitAllAsleep("after inflate")
    // 6. Save while asleep, restore into a fresh world: balloons start awake at the saved pose.
    do {
        let saved = try w.captureOwnedCheckpoint()
        let c = appLikeWorld(); c.setMaterialTailRowCandidateEnabled(true)
        var g = try c.restoreOwnedCheckpoint(saved, obstacles: snapshot(tt, []), assets: assets)
        let p0 = Dictionary(uniqueKeysWithValues: g.metadata.balloons.map { ($0.centroid.x, $0.centroid.y) }.enumerated().map { ($0.offset, $0.element) })
        var maxMove: Float = 0, last = g.metadata.balloons.map { $0.vertices }
        for _ in 0..<60 { g = try c.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps)
            maxMove = max(maxMove, zip(last, g.metadata.balloons.map { $0.vertices }).map { zip($0, $1).map { simd_distance($0, $1) }.max()! }.max()!)
            last = g.metadata.balloons.map { $0.vertices } }
        print(String(format: "save while asleep (%d bytes) -> restore: %d balloons, asleep right after restore %d, max per-frame vertex move over 60 frames %.3f mm, centroids %@",
            saved.count, g.metadata.balloons.count, c.sleepingBalloonIDs.count, maxMove * 1000, "\(p0.count)"))
    }
    // 7. A refused frame (fault hook on the awake Round) while the others sleep: rolled back and recovered.
    do {
        try step([.selectionChanged(ids: [shapeID(.round)])])
        let asleepBefore = w.sleepingBalloonIDs.sorted()
        w.txnFixtureRefusal = (bodyID: shapeID(.round), reason: "probe-refusal")
        tt += dt
        var outcome = "accepted"
        do { f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps) }
        catch {
            let r = w.recoverRefusedFrame(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps)
            outcome = r.event.outcome; if let g = r.frame { f = g }
        }
        for _ in 0..<30 { try step() }
        print("refused frame with sleepers \(asleepBefore): \(outcome); asleep after recovery + 30 frames \(w.sleepingBalloonIDs.sorted()), tick \(f.metadata.tick)")
    }
    print(String(format: "cost: all asleep %.3f ms/frame (%d frames), all awake %.3f ms/frame (%d frames)",
        cost.asleep / Double(max(cost.nAsleep, 1)), cost.nAsleep, cost.awake / Double(max(cost.nAwake, 1)), cost.nAwake))
    exit(0)
}
if args.count > 7 && args[7] == "wgone" {
    // A window pressing a resting balloon disappears. Per family (BS_WGONE_FAMILIES, default all
    // seven; sleep off): the balloon falls onto the floor and rests 3 s, a window appears over its
    // top pressing BS_WGONE_DEPTH (default 0.03 m) into its bounding box (BS_WGONE_SIDE=1: from the
    // right side, the balloon against the left screen edge), holds 1 s, disappears; 1.5 s after.
    // Prints the largest per-frame vertex move and its shape-only part (after the best rigid fit)
    // while it appears and after it is gone, the centroid's push-down and its rise above the
    // pre-press rest afterwards (hop), and the frames until every vertex moves < 0.5 mm per frame.
    // BS_FRAMES=<dir>: frames from 10 before the window goes to <dir>/<family>/, BS_LABEL a header label.
    typealias P = SIMD2<Double>
    let env = ProcessInfo.processInfo.environment
    let fams = (env["BS_WGONE_FAMILIES"] ?? "round,heart,donut,bunny,notes,rabbit-cookie,treble").split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) }
    let depth = Double(env["BS_WGONE_DEPTH"] ?? "") ?? 0.03
    let side = env["BS_WGONE_SIDE"] == "1"
    // BS_WGONE_SHELF=1: the balloon rests on a window top (a shelf) instead, which then disappears:
    // the centroid's fall after 5/10/15/20/30 frames (a support that is gone must not hold it up).
    let shelf = env["BS_WGONE_SHELF"] == "1"
    // BS_WGONE_MOVE=<m/s>: instead of disappearing, the pressing window moves away (up, or right
    // with BS_WGONE_SIDE) at that speed, as a dragged window (velocity and previous frame set).
    let moveAway = Double(env["BS_WGONE_MOVE"] ?? "")
    let frameRoot = env["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    var s = settings; s.balloonSleepOptions = BalloonSleepOptions(enabled: false)
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    for shape in fams {
        let w = appLikeWorld(); w.setMaterialTailRowCandidateEnabled(true)
        var tt = 0.0
        var f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: catalog.map { .registerMesh($0) } + [.applySettings(s)], substepsPerFrame: substeps)
        f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: [birth(shape, Vector2(x: side ? 0.2 : 1.6, y: shelf ? 0.75 : 0.4))], substepsPerFrame: substeps)
        var windows: [WindowObstacle] = shelf ? [WindowObstacle(id: 32, frame: BoardRect(x: 1.0, y: -0.5, width: 1.2, height: 0.8), layer: .normal, cornerRadius: 10 / 455.4)] : []
        var view: (c: P, span: Double)? = nil, frameNo = 0, phase = "rest"
        let dir = frameRoot.map { $0.appendingPathComponent(shape.rawValue, isDirectory: true) }
        if let d = dir { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        func pose() -> [P] { f.metadata.balloons.first.map { $0.vertices.map { P(Double($0.x), Double($0.y)) } } ?? [] }
        func render() {
            guard let d = dir, let v = view, let b = f.metadata.balloons.first else { return }
            let px = 420, header = 30, sc = Double(px) / v.span
            guard let ctx = CGContext(data: nil, width: px, height: px + header, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: px, height: px + header))
            ctx.setLineJoin(.round)
            func pt(_ p: P) -> CGPoint { CGPoint(x: (p.x - v.c.x) * sc + Double(px) / 2, y: (p.y - v.c.y) * sc + Double(px) / 2) }
            ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: px, height: px))
            ctx.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(px), height: pt(P(0, 0)).y))
            for wo in windows {
                let a = pt(P(wo.frame.minX, wo.frame.minY)), c = pt(P(wo.frame.maxX, wo.frame.maxY))
                ctx.setFillColor(CGColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)); ctx.fill(CGRect(x: a.x, y: a.y, width: c.x - a.x, height: c.y - a.y))
            }
            ctx.beginPath()
            var k = 0
            for n in b.loopSizes {
                for i in 0..<n { let q = pt(P(Double(b.vertices[k + i].x), Double(b.vertices[k + i].y))); if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }
                ctx.closePath(); k += n
            }
            ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 0.45)); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.9))
            ctx.setLineWidth(1.4); ctx.drawPath(using: .eoFillStroke)
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 10, y: Double(px) - 16, width: 0.01 * sc, height: 3))   // 1 cm
            ctx.restoreGState()
            ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: px, width: px, height: header))
            let font = CTFontCreateWithName("Menlo" as CFString, 12, nil)
            let label = (env["BS_LABEL"].map { $0 + "  " } ?? "") + String(format: "%@ %@ t=%5.2f", shape.rawValue, phase, tt)
            let attr = NSAttributedString(string: label, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)])
            ctx.textPosition = CGPoint(x: 8, y: Double(px) + 10); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
            frameNo += 1
            guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(d.appendingPathComponent(String(format: "%04d.png", frameNo)) as CFURL,
                UTType.png.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
        }
        // Per frame: (largest vertex move, shape-only move, centroid y).
        func stepMeasured(_ n: Int, draw: Bool) throws -> [(move: Double, shape: Double, cy: Double)] {
            var out: [(Double, Double, Double)] = []
            for _ in 0..<n {
                let a = pose()
                tt += dt; f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, windows), commands: [], substepsPerFrame: substeps)
                let o = pose()
                guard a.count == o.count, !o.isEmpty else { out.append((0, 0, 0)); continue }
                let ca = a.reduce(P(0, 0), +) / Double(a.count), co = o.reduce(P(0, 0), +) / Double(o.count)
                var sxy = 0.0, sdot = 0.0
                for i in o.indices { let u = a[i] - ca, v = o[i] - co; sdot += simd_dot(u, v); sxy += u.x * v.y - u.y * v.x }
                let th = atan2(sxy, sdot), c = cos(th), sn = sin(th)
                var mv = 0.0, sh = 0.0
                for i in o.indices {
                    mv = max(mv, simd_distance(a[i], o[i]))
                    let u = a[i] - ca; sh = max(sh, simd_distance(P(c * u.x - sn * u.y, sn * u.x + c * u.y) + co, o[i]))
                }
                out.append((mv, sh, co.y))
                if draw { render() }
            }
            return out
        }
        _ = try stepMeasured(180, draw: false)
        let o = pose(), xs = o.map(\.x), ys = o.map(\.y)
        let restY = o.reduce(P(0, 0), +).y / Double(o.count)
        view = (P(0.5 * (xs.min()! + xs.max()!), 0.5 * (ys.min()! + ys.max()!)), 1.15 * max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) + 0.1)
        if shelf {
            let held = try stepMeasured(10, draw: true)
            windows = []; phase = "shelf gone"
            let gone = try stepMeasured(60, draw: true)
            let y0 = held.last!.cy
            print(String(format: "%@ shelf gone: centroid fall after 5/10/15/20/30 frames %@ mm; max per-frame vertex move %.2f mm (shape %.2f)", shape.rawValue,
                [4, 9, 14, 19, 29].map { String(format: "%.1f", (y0 - gone[$0].cy) * 1000) }.joined(separator: "/"), gone.map(\.move).max()! * 1000, gone.map(\.shape).max()! * 1000))
            continue
        }
        windows = [side
            ? WindowObstacle(id: 31, frame: BoardRect(x: xs.max()! - depth, y: -0.05, width: 0.5, height: ys.max()! + 0.3), layer: .normal, cornerRadius: 10 / 455.4)
            : WindowObstacle(id: 31, frame: BoardRect(x: xs.min()! - 0.05, y: ys.max()! - depth, width: xs.max()! - xs.min()! + 0.1, height: 0.5), layer: .normal, cornerRadius: 10 / 455.4)]
        phase = "window"
        let appear = try stepMeasured(50, draw: false)
        let pressed = try stepMeasured(10, draw: true)
        let pressedY = pressed.last!.cy
        windows = []; phase = "gone"
        var gone: [(move: Double, shape: Double, cy: Double)] = []
        if let v = moveAway, let w0 = pressed.isEmpty ? nil : Optional(WindowObstacle(id: 31, frame: side
                ? BoardRect(x: xs.max()! - depth, y: -0.05, width: 0.5, height: ys.max()! + 0.3)
                : BoardRect(x: xs.min()! - 0.05, y: ys.max()! - depth, width: xs.max()! - xs.min()! + 0.1, height: 0.5), layer: .normal, cornerRadius: 10 / 455.4)) {
            phase = String(format: "moves away %.1f m/s", v)
            let u = side ? P(1, 0) : P(0, 1)
            for k in 0..<90 {
                var w = w0
                func at(_ n: Int) -> BoardRect { BoardRect(x: w0.frame.x + u.x * v * dt * Double(n), y: w0.frame.y + u.y * v * dt * Double(n), width: w0.frame.width, height: w0.frame.height) }
                w.frame = at(k + 1); w.previousFrame = at(k); w.velocity = Vector2(x: u.x * v, y: u.y * v)
                windows = [w]
                gone += try stepMeasured(1, draw: true)
            }
            windows = []
        } else {
            gone = try stepMeasured(90, draw: true)
        }
        let settleAt = (gone.lastIndex { $0.move >= 0.0005 } ?? -1) + 1
        let fail = f.metadata.balloons.first == nil ? " (balloon lost)" : ""
        print(String(format: "%@ %@: appear max %.2f mm (shape %.2f); pressed centroid %+.1f mm; gone max %.2f mm (shape %.2f) at frame %d, frame 0 %.2f mm, frames >5 mm %d; rise above rest %.1f mm (above pressed %.1f); settled after %d frames%@",
            shape.rawValue, side ? "side" : "top", appear.map(\.move).max()! * 1000, appear.map(\.shape).max()! * 1000, (pressedY - restY) * 1000,
            gone.map(\.move).max()! * 1000, gone.map(\.shape).max()! * 1000, gone.indices.max { gone[$0].move < gone[$1].move }!, gone[0].move * 1000,
            gone.filter { $0.move > 0.005 }.count, (gone.map(\.cy).max()! - restY) * 1000, (gone.map(\.cy).max()! - pressedY) * 1000, settleAt, fail))
    }
    exit(0)
}
if args.count > 7 && args[7].hasPrefix("drag") {
    // Idle-sleep cost: N mixed balloons (as "many") settle BS_DRAG_SETTLE s (default 15), then the
    // first is grabbed and dragged on a 0.3 m circle (6 s period) centred 1.5 m up for 20 s
    // (BS_DRAG_SEPARATE=1: a separate Nth balloon above the settled pile instead). Physics thread
    // CPU per frame (mean, median, p95, max) and the mean number asleep. BS_SLEEP_OFF=1 disables sleep.
    let count = Int(args[7].dropFirst(4)) ?? 10
    var s = settings; if ProcessInfo.processInfo.environment["BS_SLEEP_OFF"] == "1" { s.balloonSleepOptions = BalloonSleepOptions(enabled: false) }
    let w = appLikeWorld(); w.setMaterialTailRowCandidateEnabled(true)
    // BS_PILE_LOAD=<file>: start from a pile saved by BS_PILE_SAVE=<file> (written after the settle)
    // instead of the births (variant A/B from one settled state; restored balloons start awake).
    let pileLoad = ProcessInfo.processInfo.environment["BS_PILE_LOAD"]
    var tt = 0.0, f = try pileLoad.map { try w.restoreOwnedCheckpoint(try Data(contentsOf: URL(fileURLWithPath: $0)), obstacles: snapshot(0, []), assets: assets) }
        ?? w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: assets.map { .registerMesh($0) } + [.applySettings(s)], substepsPerFrame: substeps)
    let families: [BalloonShape] = [.round, .heart, .bunny, .notes, .rabbitCookie, .treble]
    let pileCount = ProcessInfo.processInfo.environment["BS_DRAG_SEPARATE"] == "1" ? count - 1 : count
    // BS_DRAG_LAYOUT=<k>: rotate the family order by k and shift the pile k%3 * 40 mm (other pile configurations).
    let layout = Int(ProcessInfo.processInfo.environment["BS_DRAG_LAYOUT"] ?? "") ?? 0
    if pileLoad == nil {
        let commands: [WorldCommand] = (0..<pileCount).map { k in
            let x = 0.3 + Double(k % 6) * 0.45 + Double(layout % 3) * 0.04
            let y = 0.5 + Double(k / 6) * 0.5
            return birth(families[(k + layout) % families.count], Vector2(x: x, y: y))
        }
        f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: commands, substepsPerFrame: substeps)
    }
    // BS_DRAG_SETTLE=<s> (default 15); the last second's per-balloon largest vertex speed is printed.
    let settleFrames = Int((Double(ProcessInfo.processInfo.environment["BS_DRAG_SETTLE"] ?? "") ?? 15) * 60)
    var lastV: [BalloonID: [SIMD2<Float>]] = [:], peakV: [BalloonID: Float] = [:]
    // BS_DRAG_TRACE=1: every 2 s of settle, the asleep ids and each balloon's peak vertex speed (mm/s).
    let trace = ProcessInfo.processInfo.environment["BS_DRAG_TRACE"] == "1"
    var traceLast: [BalloonID: [SIMD2<Float>]] = [:], tracePeak: [BalloonID: Float] = [:]
    // BS_SLEEPDIAG=1 (with BS_DRAG_TRACE=1): per trace window and awake balloon, frames not still by
    // speed (s), drift (d), gas (g) or ineligibility (reason:count), the worst frame move (mm) and its
    // vertex, the most frequent fast vertex, the worst drift (mm) and the last still seconds.
    struct SleepDiag { var speed = 0, drift = 0, gas = 0, frames = 0; var inel: [String: Int] = [:]; var worst = 0.0, worstV = -1
        var fastV: [Int: Int] = [:]; var maxDrift = 0.0, quiet = 0.0 }
    var sleepDiag: [BalloonID: SleepDiag] = [:]
    if ProcessInfo.processInfo.environment["BS_SLEEPDIAG"] == "1" {
        PhysicsWorld.diagnosticSleepHook = { id, moved, vertex, drift, gas, inel, quiet in
            var d = sleepDiag[id] ?? SleepDiag()
            d.frames += 1
            if moved > PhysicsWorld.sleepMaxSpeed * dt { d.speed += 1; d.fastV[vertex, default: 0] += 1 }
            if drift > PhysicsWorld.sleepMaxDrift { d.drift += 1 }
            if gas { d.gas += 1 }
            if let r = inel { d.inel[r, default: 0] += 1 }
            if moved > d.worst { d.worst = moved; d.worstV = vertex }
            d.maxDrift = max(d.maxDrift, drift); d.quiet = quiet
            sleepDiag[id] = d
        }
    }
    // BS_PILESTAGE=<balloon index>:<frame0>-<frame1>:<v1/v2...>: during those settle frames, per substep
    // stage of that balloon, the largest vertex move since its previous stage (mm, vertex) and the
    // watched vertices' moves; and every regular contact row on a watched vertex (as the vertex or an
    // edge end): peer, penetration, normal, requested slide and friction correction (mm). Serial stages.
    var pileStageFrame = -1
    let pileStageSpec = ProcessInfo.processInfo.environment["BS_PILESTAGE"]?.split(separator: ":").map(String.init) ?? []
    let pileStageStart = pileStageSpec.count >= 3 ? (pileStageSpec[1].split(separator: "-").compactMap { Int($0) }.first ?? 0) : -1
    if pileStageSpec.count >= 3 { PhysicsWorld.parallelBodyStagesMinBalloons = 1 << 30 }
    func installPileStage() {
        let spec = pileStageSpec
        guard let bi = Int(spec[0]), bi < f.metadata.balloons.count, let body = w.debugBody(of: f.metadata.balloons[bi].id) else {
            print("pstage: balloon index \(spec[0]) not found among \(f.metadata.balloons.count)"); return }
        let fr = spec[1].split(separator: "-").compactMap { Int($0) }
        let watch = spec[2].split(separator: "/").compactMap { Int($0) }
        let f0 = fr.first ?? 0, f1 = fr.last ?? Int.max
        let ids = Dictionary(uniqueKeysWithValues: f.metadata.balloons.compactMap { b in w.debugBody(of: b.id).map { (ObjectIdentifier($0), "\(b.shape.rawValue)\(b.id)") } })
        var prev: [Vector2] = [], prevHist: [Vector2] = [], massPrinted = false
        // BS_PILESTAGE_ALL=1: also every other body's mass-weighted move per stage ("pall" lines, um and mg).
        let all = ProcessInfo.processInfo.environment["BS_PILESTAGE_ALL"] == "1"
        var allPrev: [ObjectIdentifier: [Vector2]] = [:]
        SoftBalloon.diagnosticAnyStageHook = { name, b in
            guard pileStageFrame >= f0, pileStageFrame <= f1 else { return }
            if all {
                let x = b.positions, ms = b.masses, key = ObjectIdentifier(b)
                if name != "0外力", let p = allPrev[key], p.count == x.count {
                    var cm = Vector2.zero, mt = 0.0
                    for i in x.indices where i < ms.count { cm += (x[i] - p[i]) * ms[i]; mt += ms[i] }
                    if mt > 0 { print(String(format: "pall f%d %@ %@ %+.3f %+.3f %.3f", pileStageFrame, name, ids[key] ?? "?", cm.x / mt * 1e6, cm.y / mt * 1e6, mt * 1e6)) }
                }
                allPrev[key] = x
            }
            guard b === body else { return }
            let x = b.positions, h = b.previousPositions
            if name == "0外力" { prev = x; prevHist = h; return }
            guard prev.count == x.count, prevHist.count == h.count else { prev = x; prevHist = h; return }
            var best = 0.0, bv = -1
            for i in x.indices { let d = x[i].distance(to: prev[i]); if d > best { best = d; bv = i } }
            // the body's mass-weighted mean move in this stage (um)
            let ms = b.masses; var cm = Vector2.zero, mt = 0.0
            for i in x.indices where i < ms.count { cm += (x[i] - prev[i]) * ms[i]; mt += ms[i] }
            if mt > 0 { cm = cm * (1 / mt) }
            var line = String(format: "pstage f%d %@ max %.3f @v%d com(%+.2f,%+.2f)um", pileStageFrame, name, best * 1000, bv, cm.x * 1e6, cm.y * 1e6)
            for v in watch where v < x.count { let d = x[v] - prev[v]; line += String(format: " v%d(%+.3f,%+.3f)", v, d.x * 1000, d.y * 1000) }
            // history (previous position) shifts of the watched vertices in this stage
            for v in watch where v < h.count { let d = h[v] - prevHist[v]; if d.length > 1e-7 { line += String(format: " h%d(%+.3f,%+.3f)", v, d.x * 1000, d.y * 1000) } }
            if name == "8终" { let vv = b.velocities; for v in watch where v < x.count { line += String(format: " vel%d(%+.1f,%+.1f)", v, vv[v].x * 1000, vv[v].y * 1000) } }
            // BS_PILESTAGE_MASS=1: the watched vertices' masses (mg) and the body's mean vertex mass, once.
            if name == "8终" && ProcessInfo.processInfo.environment["BS_PILESTAGE_MASS"] == "1" && !massPrinted {
                massPrinted = true
                line += String(format: " mean-mass %.1fmg", ms.reduce(0, +) / Double(max(ms.count, 1)) * 1e6)
                for v in watch where v < ms.count { line += String(format: " m%d %.1fmg", v, ms[v] * 1e6) }
            }
            print(line); prev = x; prevHist = h
        }
        ContactSolver.diagnosticPairRowHook = { a, v, e, e0, e1, t, pen, n, slide, corr, kind in
            guard pileStageFrame >= f0, pileStageFrame <= f1 else { return }
            let onA = a === body && watch.contains(v), onE = e === body && (watch.contains(e0) || watch.contains(e1))
            guard onA || onE else { return }
            let na = ids[ObjectIdentifier(a)] ?? "?", ne = ids[ObjectIdentifier(e)] ?? "?"
            print(String(format: "   prow f%d k%d %@ v%d -> %@ e%d-%d t%.2f pen %.3f n(%+.2f,%+.2f) slide %+.3f corr %+.3f", pileStageFrame, kind, na, v, ne, e0, e1, t, pen * 1000, n.x, n.y, slide * 1000, corr * 1000))
        }
    }
    // BS_DEEPDIAG=<frame0>-<frame1>: during those settle frames, every deep pair of every substep
    // (bodies, centre distance and target in mm, push in um, vertices inside the other outline).
    let deepDiag = ProcessInfo.processInfo.environment["BS_DEEPDIAG"]?.split(separator: "-").compactMap { Int($0) } ?? []
    if deepDiag.count == 2 {
        let ids = Dictionary(uniqueKeysWithValues: f.metadata.balloons.compactMap { x in w.debugBody(of: x.id).map { (ObjectIdentifier($0), "\(x.shape.rawValue)\(x.id)") } })
        PhysicsWorld.diagnosticDeepPairHook = { a, b, d, target, step, ina, inb in
            guard pileStageFrame >= deepDiag[0], pileStageFrame <= deepDiag[1] else { return }
            print(String(format: "deep f%d %@ %@ d %.1f target %.1f push %.0f um inside %d/%d", pileStageFrame, ids[ObjectIdentifier(a)] ?? "?", ids[ObjectIdentifier(b)] ?? "?",
                         d * 1000, target * 1000, step * 1e6, ina, inb))
        }
    }
    for k in 0..<settleFrames {
        pileStageFrame = k; rowStatFrame = k
        if k == pileStageStart { installPileStage() }
        tt += dt; f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps); foldTrace(f)
        if trace && k % 120 == 119 && PhysicsWorld.diagnosticSleepHook != nil {
            for id in sleepDiag.keys.sorted() { let d = sleepDiag[id]!
                let shape = f.metadata.balloons.first { $0.id == id }.map { $0.shape.rawValue } ?? "?"
                let fast = d.fastV.max { $0.value < $1.value }
                print(String(format: "   diag %d %@: frames %d speed %d drift %d gas %d %@ worst %.2f mm @v%d fastest v%d x%d maxdrift %.2f mm quiet %.2f s", id, shape, d.frames, d.speed, d.drift, d.gas,
                    d.inel.map { "\($0.key):\($0.value)" }.sorted().joined(separator: ","), d.worst * 1000, d.worstV, fast?.key ?? -1, fast?.value ?? 0, d.maxDrift * 1000, d.quiet))
            }
            sleepDiag = [:]
        }
        if trace {
            for b in f.metadata.balloons {
                if let a = traceLast[b.id], a.count == b.vertices.count { tracePeak[b.id] = max(tracePeak[b.id] ?? 0, zip(a, b.vertices).map { simd_distance($0, $1) }.max()! / Float(dt) * 1000) }
                traceLast[b.id] = b.vertices
            }
            if k % 120 == 119 {
                print(String(format: "t=%5.1f asleep %@ | ", tt, "\(w.sleepingBalloonIDs.sorted())") + f.metadata.balloons.map { String(format: "%d:%.1f", $0.id, tracePeak[$0.id] ?? -1) }.joined(separator: " "))
                tracePeak = [:]
                for s in f.metadata.balloons where w.sleepingBalloonIDs.contains(s.id) {
                    func box(_ v: [SIMD2<Float>]) -> (Float, Float, Float, Float) { (v.map(\.x).min()!, v.map(\.y).min()!, v.map(\.x).max()!, v.map(\.y).max()!) }
                    let a = box(s.vertices)
                    let near = f.metadata.balloons.filter { $0.id != s.id }.map { o -> String in
                        let b = box(o.vertices), gap = max(max(b.0 - a.2, a.0 - b.2), max(b.1 - a.3, a.1 - b.3))
                        let dmin = s.vertices.map { p in o.vertices.map { simd_distance(p, $0) }.min()! }.min()!
                        return String(format: "%d(%@) aabbGap %.1f mm vtx %.1f mm", o.id, o.layer.rawValue, gap * 1000, dmin * 1000) }
                    print("   sleeper \(s.id) layer \(s.layer.rawValue): " + near.joined(separator: "; "))
                }
            }
        }
        if let path = ProcessInfo.processInfo.environment["BS_DRAG_CSV"], k >= settleFrames - 240 {
            var rows = k == settleFrames - 240 ? "frame,balloon,shape,cx_mm,cy_mm,layer\n" : ""
            for (bi, b) in f.metadata.balloons.enumerated() { rows += String(format: "%d,%d,%@,%.3f,%.3f,%@\n", k, bi, b.shape.rawValue, Double(b.centroid.x) * 1000, Double(b.centroid.y) * 1000, b.layer.rawValue) }
            if let h = FileHandle(forWritingAtPath: path), k > settleFrames - 240 { h.seekToEndOfFile(); h.write(rows.data(using: .utf8)!); h.closeFile() }
            else { try rows.write(toFile: path, atomically: true, encoding: .utf8) }
        }
        if k >= settleFrames - 60 { for b in f.metadata.balloons {
            if let a = lastV[b.id], a.count == b.vertices.count { peakV[b.id] = max(peakV[b.id] ?? 0, zip(a, b.vertices).map { simd_distance($0, $1) }.max()! / Float(dt) * 1000) }
            lastV[b.id] = b.vertices } }
    }
    if let save = ProcessInfo.processInfo.environment["BS_PILE_SAVE"] {
        try w.captureOwnedCheckpoint().write(to: URL(fileURLWithPath: save))
    }
    // Pairs within deep-pair reach (0.85 x equal-area radii by net outline area) by vertex mean (vm) or area centroid (ac).
    do {
        let bs = f.metadata.balloons
        func v(_ p: SIMD2<Float>) -> Vector2 { Vector2(x: Double(p.x), y: Double(p.y)) }
        let radii = bs.map { b -> Double in
            var k = 0, a = 0.0
            for (li, n) in b.loopSizes.enumerated() { var s = 0.0
                for i in 0..<n { let p = b.vertices[k + i], q = b.vertices[k + (i + 1) % n]; s += Double(p.x * q.y - q.x * p.y) }
                a += (li == 0 ? 1 : -1) * abs(s) / 2; k += n }
            return (a / Double.pi).squareRoot() }
        var near: [String] = []
        for i in bs.indices { for j in (i + 1)..<bs.count where bs[i].layer == bs[j].layer {
            let thr = 0.85 * (radii[i] + radii[j]), dv = v(bs[i].centroid).distance(to: v(bs[j].centroid)), da = v(bs[i].areaCentroid).distance(to: v(bs[j].areaCentroid))
            if dv < thr || da < thr { near.append(String(format: "%@%d-%@%d vm %.3f ac %.3f thr %.3f", bs[i].shape.rawValue, i, bs[j].shape.rawValue, j, dv, da, thr)) }
        } }
        print("deep reach pairs: " + (near.isEmpty ? "none" : near.joined(separator: "; ")))
    }
    print("last settle second, largest vertex speed mm/s: " + f.metadata.balloons.map { String(format: "%@%@ %.2f", $0.shape.rawValue, w.sleepingBalloonIDs.contains($0.id) ? "(z)" : "", peakV[$0.id] ?? -1) }.joined(separator: ", "))
    if ProcessInfo.processInfo.environment["BS_DRAG_FLUTTER"] == "1", let worst = f.metadata.balloons.max(by: { (peakV[$0.id] ?? 0) < (peakV[$1.id] ?? 0) }) {
        // 12 more frames: the fastest vertex of the fastest balloon, its per-frame moves and distance to other outlines.
        var history: [[SIMD2<Float>]] = [worst.vertices]
        for _ in 0..<12 { tt += dt; f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps)
            history.append(f.metadata.balloons.first { $0.id == worst.id }!.vertices) }
        let n = worst.vertices.count
        func peakMove(at vertex: Int) -> Float {
            let distances = (1..<history.count).map { frame in
                simd_distance(history[frame][vertex], history[frame - 1][vertex])
            }
            return distances.max()!
        }
        let v = (0..<n).max { peakMove(at: $0) < peakMove(at: $1) }!
        let moves = (1..<history.count).map { String(format: "%+.2f,%+.2f", (history[$0][v].x - history[$0 - 1][v].x) * 1000, (history[$0][v].y - history[$0 - 1][v].y) * 1000) }
        let p = history.last![v]
        let others = f.metadata.balloons.filter { $0.id != worst.id }.map { o in (o.shape.rawValue, o.vertices.map { simd_distance($0, p) }.min()!) }.min { $0.1 < $1.1 }!
        let fastCount = (0..<n).filter { peakMove(at: $0) > 0.0005 }.count
        print("flutter: \(worst.shape.rawValue) id \(worst.id) vertex \(v)/\(n) (loopSizes \(worst.loopSizes)) at (\(String(format: "%.3f,%.3f", p.x, p.y))); per-frame moves mm: \(moves.joined(separator: " ")); nearest other outline \(others.0) \(String(format: "%.1f", others.1 * 1000)) mm; vertices moving >0.5 mm/frame: \(fastCount)")
    }
    // BS_DRAG_SKIP=1: stop after the settle report (pile-sleep measurements).
    if ProcessInfo.processInfo.environment["BS_DRAG_SKIP"] == "1" { print("drag skipped (BS_DRAG_SKIP)"); exit(0) }
    let settledAsleep = w.sleepingBalloonIDs.count
    // BS_DRAG_SEPARATE=1: the pile has N-1 balloons; the Nth is born above it after the settle and
    // dragged on a 0.2 m circle centred 1.75 m up, clear of the pile (most at rest, one dragged).
    let separate = ProcessInfo.processInfo.environment["BS_DRAG_SEPARATE"] == "1"
    if separate {
        f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(tt, []), commands: [birth(.round, Vector2(x: 1.66, y: 1.75))], substepsPerFrame: substeps)
    }
    let dragged = separate ? f.metadata.balloons.max { $0.id < $1.id }! : f.metadata.balloons[0]
    let id = dragged.id, c0 = dragged.centroid
    let centre = separate ? Vector2(x: 1.66, y: 1.75) : Vector2(x: 1.66, y: 1.5), radius = separate ? 0.2 : 0.3
    var costs: [Double] = [], asleep = 0, dragTrack = ""   // BS_DRAG_TRACK=<file>: dragged centroid per frame
    let frames = 20 * 60
    for k in 0...frames {
        let tc = Double(k) * dt, a = 2 * Double.pi * tc / 6
        var p = Vector2(x: centre.x + radius * cos(a), y: centre.y + radius * sin(a))
        if tc < 1 { p = Vector2(x: Double(c0.x) + (p.x - Double(c0.x)) * tc, y: Double(c0.y) + (p.y - Double(c0.y)) * tc) }
        let cmd: WorldCommand = k == 0 ? .grabBegin(id: id, worldPoint: Vector2(x: Double(c0.x), y: Double(c0.y))) : (k == frames ? .grabEnd : .grabMove(worldPoint: p))
        tt += dt
        let t0 = clock_gettime_nsec_np(perfClock)
        f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [cmd], substepsPerFrame: substeps)
        costs.append(Double(clock_gettime_nsec_np(perfClock) - t0) / 1e6); foldTrace(f)
        asleep += w.sleepingBalloonIDs.count
        if let path = ProcessInfo.processInfo.environment["BS_DRAG_TRACK"], let b = f.metadata.balloons.first(where: { $0.id == id }) {
            dragTrack += String(format: "%d,%.9f,%.9f,%d\n", k, Double(b.centroid.x), Double(b.centroid.y), w.sleepingBalloonIDs.count)
            if k == frames { try dragTrack.write(toFile: path, atomically: true, encoding: .utf8) }
        }
    }
    let sorted = costs.sorted()
    print(String(format: "drag%d: %d balloons, asleep after %.0f s settle %d; while dragging one for 20 s: physics CPU mean %.2f, median %.2f, p95 %.2f, max %.2f ms/frame; mean asleep %.1f",
        count, f.metadata.balloons.count, Double(settleFrames) / 60, settledAsleep, costs.reduce(0, +) / Double(costs.count), sorted[sorted.count / 2], sorted[Int(Double(sorted.count) * 0.95)], sorted.last!,
        Double(asleep) / Double(costs.count)))
    printTraceHash(w)
    exit(0)
}
if args.count > 7 && args[7].hasPrefix("stack") {
    // Resting-pile motion (idle-sleep diagnosis): a fresh app-like world, BS_STACK_SHAPES
    // (default round,round,round) born in one column so they land on each other, then
    // per-balloon centroid and vertex speeds per second of simulated time.
    // BS_STACK_SECONDS (default 20), BS_STACK_X (default 1.66), BS_STACK_CSV=<file>
    // writes per-frame rows (frame, balloon, centroid speed, max vertex speed, rms vertex speed).
    let env = ProcessInfo.processInfo.environment
    let shapes = (env["BS_STACK_SHAPES"] ?? "round,round,round").split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) }
    let seconds = Double(env["BS_STACK_SECONDS"] ?? "") ?? 20
    let x0 = Double(env["BS_STACK_X"] ?? "") ?? 1.66
    // BS_STACK_CHANNEL=<width m>: two static full-height windows leave a channel of this width around x0.
    let channelWidth = Double(env["BS_STACK_CHANNEL"] ?? "") ?? 0
    let walls: [WindowObstacle] = channelWidth > 0 ? [
        WindowObstacle(id: 11, frame: BoardRect(x: x0 - channelWidth / 2 - 1, y: -0.5, width: 1, height: display.height + 1), layer: .normal, cornerRadius: 10 / 455.4),
        WindowObstacle(id: 12, frame: BoardRect(x: x0 + channelWidth / 2, y: -0.5, width: 1, height: display.height + 1), layer: .normal, cornerRadius: 10 / 455.4)] : []
    func snapshot(_ t: Double, _ w: [WindowObstacle]) -> ObstacleSnapshot { ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: w + walls) }
    let w = appLikeWorld()
    if env["BS_STACK_TAILROW"] != "0" { w.setMaterialTailRowCandidateEnabled(true) }   // as the app's world
    var f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
    f = try w.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: shapes.enumerated().map { k, s in
        birth(s, Vector2(x: x0 + (k % 2 == 0 ? 0 : 0.02), y: 0.35 + Double(k) * 0.45)) }, substepsPerFrame: substeps)
    var tt = 0.0, rows = "frame,balloon,shape,cspeed_mm_s,vmax_mm_s,vrms_mm_s,cy_mm,cx_mm,area_cm2\n"
    var last = f.metadata.balloons.map { $0.vertices }, lastC = f.metadata.balloons.map(\.centroid)
    var perSecond: [[(c: Double, vmax: Double)]] = Array(repeating: [], count: f.metadata.balloons.count)
    let frames = Int(seconds / dt)
    var stepMS = 0.0
    for k in 1...frames {
        tt += dt
        let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []), commands: [], substepsPerFrame: substeps)
        stepMS += Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e6
        while perSecond.count < f.metadata.balloons.count { perSecond.append([]) }
        for (bi, b) in f.metadata.balloons.enumerated() where bi < last.count && bi < lastC.count && last[bi].count == b.vertices.count {
            let d = zip(b.vertices, last[bi]).map { Double(simd_distance($0, $1)) / dt * 1000 }
            let vmax = d.max() ?? 0, vrms = (d.map { $0 * $0 }.reduce(0, +) / Double(max(d.count, 1))).squareRoot()
            let cs = Double(simd_distance(b.centroid, lastC[bi])) / dt * 1000
            perSecond[bi].append((cs, vmax))
            if env["BS_STACK_CSV"] != nil {
                let o = Array(b.vertices.prefix(b.loopSizes.first ?? b.vertices.count))
                var a = 0.0; for i in o.indices { let p = o[i], q = o[(i + 1) % o.count]; a += Double(p.x * q.y - q.x * p.y) }
                rows += String(format: "%d,%d,%@,%.3f,%.3f,%.3f,%.3f,%.3f,%.4f\n", k, bi, b.shape.rawValue, cs, vmax, vrms, Double(b.centroid.y) * 1000, Double(b.centroid.x) * 1000, abs(a) / 2 * 1e4)
            }
        }
        last = f.metadata.balloons.map { $0.vertices }; lastC = f.metadata.balloons.map(\.centroid)
        if k % 60 == 0 {
            let s = perSecond.enumerated().map { bi, v -> String in
                let cm = v.map(\.c).max() ?? 0, vm = v.map(\.vmax).max() ?? 0
                let y = f.metadata.balloons.indices.contains(bi) ? Double(f.metadata.balloons[bi].centroid.y) * 1000 : .nan
                let x = f.metadata.balloons.indices.contains(bi) ? Double(f.metadata.balloons[bi].centroid.x) * 1000 : .nan
                return String(format: "%@ (%.0f,%.0f) c%.2f v%.2f", f.metadata.balloons.indices.contains(bi) ? f.metadata.balloons[bi].shape.rawValue : "?", x, y, cm, vm) }
            print(String(format: "t=%2.0f s asleep %d ", tt, w.sleepingBalloonIDs.count) + s.joined(separator: " | ")); fflush(stdout)
            perSecond = Array(repeating: [], count: f.metadata.balloons.count)
        }
    }
    if let path = env["BS_STACK_CSV"] { try rows.write(toFile: path, atomically: true, encoding: .utf8) }
    print(String(format: "physics CPU %.2f ms/frame mean over %d frames (%d balloons)", stepMS / Double(frames), frames, f.metadata.balloons.count))
    exit(0)
}
if args.count > 7 && args[7].hasPrefix("many") {
    // Physics cost with N mixed balloons resting on screen (no window).
    let count = Int(args[7].dropFirst(4)) ?? 5
    let families: [BalloonShape] = [.round, .heart, .bunny, .notes, .rabbitCookie, .treble] + (generalDonut ? [.donut] : [])
    let extra: [WorldCommand] = (0..<max(0, count - 2)).map { k in
        let x = 0.3 + Double(k % 6) * 0.45
        let y = 0.5 + Double(k / 6) * 0.5
        return birth(families[(k + 2) % families.count], Vector2(x: x, y: y))
    }
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: extra, substepsPerFrame: substeps)
    for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps); foldTrace(frame) }
    var total = 0.0, worst = 0.0
    for _ in 0..<300 {
        t += dt
        let c0 = clock_gettime_nsec_np(perfClock)
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        let ms = Double(clock_gettime_nsec_np(perfClock) - c0) / 1e6
        total += ms; worst = max(worst, ms); foldTrace(frame)
    }
    print(String(format: "%d balloons (%@): physics CPU %.2f ms/frame mean, %.2f max over 300 frames",
        frame.metadata.balloons.count, frame.metadata.balloons.map(\.shape.rawValue).joined(separator: ","), total / 300, worst))
    if SoftBalloon.freeWallGapFloor > 0 {
        print(String(format: "free wall gap pass %.3f ms/frame mean over all 421 frames, %ld corrections", SoftBalloon.diagnosticFreeWallGapSeconds * 1000 / 421, SoftBalloon.diagnosticFreeWallGapCount))
    }
    printTraceHash(world)
    exit(0)
}
if args.count > 7 && args[7] == "refuse" {
    // A refusal recoverRefusedFrame cannot recover (retreat switched off), forced through the package fault hook
    // in the frame that releases a grab, handled as R141OwnedAppRuntime.advance does: Core rolls it back unlatched,
    // the frame is dropped, its commands that survive a dropped frame go first into the next frame, and only
    // `limit` (3 s) consecutive drops fall back to the runtime's pause (fail).
    let limit = Int((3 / dt).rounded())
    var carried: [WorldCommand] = [], consecutive = 0, lastOutcome = ""
    func tick(_ commands: [WorldCommand], refuse: BalloonID? = nil) -> String {
        if let refuse { world.txnFixtureRefusal = (bodyID: refuse, reason: "probe-refusal") }
        let all = carried + commands; carried = []
        t += dt
        do {
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: all, substepsPerFrame: substeps)
            consecutive = 0; return "accepted"
        } catch {
            let r = world.recoverRefusedFrame(realElapsed: dt, obstacles: snapshot(t, []), commands: all, substepsPerFrame: substeps)
            lastOutcome = r.event.outcome
            if let f = r.frame { frame = f; consecutive = 0; return "recovered" }
            guard r.event.rolledBack, consecutive < limit else { return "fail" }
            consecutive += 1; carried = all.filter(\.survivesDroppedFrame)
            return "dropped"
        }
    }
    var noRetreat = settings; noRetreat.retreatFrontEnabled = false; noRetreat.retreatBehindEnabled = false
    _ = tick([.applySettings(noRetreat)])
    let round = frame.metadata.balloons.first { $0.shape == .round }!
    let id = round.id, c = Vector2(x: Double(round.centroid.x), y: Double(round.centroid.y))
    func held() -> Bool { frame.metadata.balloons.first { $0.id == id }!.isGrabbed }
    func cursor(_ k: Int) -> Vector2 { Vector2(x: c.x - 0.01 * Double(k), y: c.y + 0.02 * Double(k)) }
    _ = tick([.grabBegin(id: id, worldPoint: c)])
    for k in 1...20 { _ = tick([.grabMove(worldPoint: cursor(k))]) }
    let tickHeld = frame.metadata.tick, heldBefore = held()
    let release = tick([.grabMove(worldPoint: cursor(21)), .grabEnd], refuse: id)
    let carriedAfterDrop = carried, latchedAfterDrop = world.ownedFailure
    let next = tick([])
    print("refused release frame: \(release) (\(lastOutcome)); held before \(heldBefore) at tick \(tickHeld); carried \(carriedAfterDrop); latched \(latchedAfterDrop ?? "nil")")
    print("next frame: \(next) at tick \(frame.metadata.tick); held \(held())")
    let y0 = frame.metadata.balloons.first { $0.id == id }!.centroid.y
    var accepted = 0
    for _ in 0..<120 where tick([]) == "accepted" { accepted += 1 }
    let y1 = frame.metadata.balloons.first { $0.id == id }!.centroid.y
    print("then \(accepted)/120 frames accepted, tick \(frame.metadata.tick), released Round centroid y \(y0) -> \(y1)")
    var drops = 0, result = ""
    repeat { result = tick([], refuse: id); if result == "dropped" { drops += 1 } } while result == "dropped"
    print("persistent refusal: \(drops) consecutive frames dropped (limit \(limit)), then \(result) (\(lastOutcome)); tick \(frame.metadata.tick), latched \(world.ownedFailure ?? "nil")")
    // A positioned birth with no free space for its actual prewarmed bounds (a window blocking every layer over
    // the whole display, fresh world) is not born; the frame is accepted.
    let fresh = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
        birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
        selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
    fresh.transactionalFrames = true; fresh.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
    let covered = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: display)], windows: [WindowObstacle(id: 3,
        frame: BoardRect(x: -0.1, y: -0.1, width: display.width + 0.2, height: display.height + 0.2), blocksAllBalloonLayers: true)])
    do {
        _ = try fresh.stepOwned(realElapsed: 0, obstacles: covered, commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
        let f = try fresh.stepOwned(realElapsed: 0, obstacles: covered, commands: [birth(.round, Vector2(x: 1.66, y: 1.0))], substepsPerFrame: substeps)
        let g = try fresh.stepOwned(realElapsed: dt, obstacles: covered, commands: [], substepsPerFrame: substeps)
        print("birth with no free space: frame accepted with \(f.metadata.balloons.count) balloons; next frame tick \(g.metadata.tick)")
    } catch { print("birth with no free space: refused \(error)") }
    exit(0)
}
if args.count > 7 && args[7] == "pinjump" {
    // Pin the settled Round at several points, each from the same checkpoint, with the pin
    // holding the anchor at the pin point (old) or the touched material where it is (new).
    // Reported: area-centroid travel from its pre-pin position and nozzle-axis turn, after the
    // given frames, for the unpinned control and each pin.
    let saved = try world.captureOwnedCheckpoint()
    func restored() throws -> (PhysicsWorld, OwnedWorldFrame) {
        let copy = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        copy.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
        let f = try copy.restoreOwnedCheckpoint(saved, obstacles: snapshot(t, []), assets: assets)
        copy.setMaterialTailRowCandidateEnabled(true)
        return (copy, f)
    }
    func v(_ p: SIMD2<Float>) -> Vector2 { Vector2(x: Double(p.x), y: Double(p.y)) }
    func run(_ pin: Vector2?, _ id: BalloonID, frames: [Int]) throws -> [(Vector2, Vector2)] {
        var (w, f) = try restored(); var tt = t; var out: [(Vector2, Vector2)] = []
        for k in 1...frames.max()! {
            tt += dt
            f = try w.stepOwned(realElapsed: dt, obstacles: snapshot(tt, []),
                commands: k == 1 && pin != nil ? [.pin(id: id, worldPoint: pin!)] : [], substepsPerFrame: substeps)
            if frames.contains(k), let b = f.metadata.balloons.first(where: { $0.id == id }) {
                out.append((v(b.areaCentroid), v(b.nozzle.axis)))
            }
        }
        return out
    }
    guard let r = frame.metadata.balloons.first(where: { $0.shape == .round }) else { print("no round"); exit(1) }
    let up = v(r.nozzle.axis) * -1.0, side = Vector2(x: -up.y, y: up.x), ac = v(r.areaCentroid)
    let proj = r.vertices.map { (v($0) - ac).x * up.x + (v($0) - ac).y * up.y }
    let wid = r.vertices.map { abs((v($0) - ac).x * side.x + (v($0) - ac).y * side.y) }
    print(String(format: "round: vertices %d, vertex mean (%.4f, %.4f), area centroid (%.4f, %.4f), gap %.1f mm, top %.1f mm above area centroid",
                 r.vertices.count, r.centroid.x, r.centroid.y, ac.x, ac.y, (v(r.centroid) - ac).length * 1000, (proj.max() ?? 0) * 1000))
    let points: [(String, Vector2)] = [("vertex mean", v(r.centroid)), ("area centroid", ac),
        ("upper 60%", ac + up * (0.6 * (proj.max() ?? 0))), ("side 60%", ac + side * (0.6 * (wid.max() ?? 0)))]
    let frames = [1, 3, 10, 120]
    let axis0 = v(r.nozzle.axis)
    func describe(_ label: String, _ samples: [(Vector2, Vector2)]) {
        let travel = samples.map { ($0.0 - ac).length * 1000 }
        let turn = samples.map { atan2(axis0.x * $0.1.y - axis0.y * $0.1.x, axis0.x * $0.1.x + axis0.y * $0.1.y) * 180 / .pi }
        print("\(label): after \(frames) frames area centroid moved \(travel.map { String(format: "%.1f", $0) }) mm, axis turned \(turn.map { String(format: "%.1f", $0) }) deg")
    }
    describe("unpinned", try run(nil, r.id, frames: frames))
    for hold in [false, true] {
        PhysicsWorld.pinHoldsTouchedMaterial = hold
        for (name, p) in points {
            describe("\(hold ? "hold material" : "anchor to point") pin at \(name)", try run(p, r.id, frames: frames))
        }
    }
    exit(0)
}
if args.count > 7 && args[7] == "commands" {
    // Exercise pin / unpin / bindForever and global softness 0 on the live route.
    let ids = frame.metadata.balloons.map(\.id)
    func run(_ label: String, _ commands: [WorldCommand], frames: Int = 90) {
        let before = frame.metadata.balloons.map { $0.centroid }
        do {
            for k in 0..<frames {
                t += dt
                frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: k == 0 ? commands : [], substepsPerFrame: substeps)
            }
            let moved = zip(before, frame.metadata.balloons.map { $0.centroid }).map { simd_distance($0, $1) }
            print("\(label): ok, centroid moved \(moved.map { String(format: "%.3f", $0) }) m, pinned \(frame.metadata.balloons.map(\.isPinned)), connections \(frame.metadata.connections.count)")
        } catch { print("\(label): FAILED \(error)") }
    }
    func radii() -> [[Float]] { frame.metadata.balloons.map { b in
        let n = b.loopSizes.first ?? b.vertices.count
        return b.vertices.prefix(n).map { simd_distance($0, b.centroid) } } }
    do {
        var frozen = settings; frozen.softness = 0
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(frozen)], substepsPerFrame: substeps)
        for _ in 0..<60 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let r0 = radii(), c0 = frame.metadata.balloons.map(\.centroid)
        for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let change = zip(r0, radii()).map { a, b in zip(a, b).map { abs($0 - $1) }.max() ?? 0 }
        let moved = zip(c0, frame.metadata.balloons.map(\.centroid)).map { simd_distance($0, $1) }
        print("softness 0 (2 s, 2 balloons): max shape change \(change.map { String(format: "%.4f", $0) }) m, centroid moved \(moved.map { String(format: "%.3f", $0) }) m")
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(settings)], substepsPerFrame: substeps)
        for _ in 0..<90 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        print("softness back to default: ok")
    } catch { print("softness 0 (2 balloons): FAILED \(error)") }
    let c = frame.metadata.balloons[0].centroid
    run("pin", [.pin(id: ids[0], worldPoint: Vector2(x: Double(c.x), y: Double(c.y)))])
    do {
        let saved = try world.captureOwnedCheckpoint()
        let copy = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        copy.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
        var restored = try copy.restoreOwnedCheckpoint(saved, obstacles: snapshot(t, []), assets: assets)
        for _ in 0..<30 { restored = try copy.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        print("pinned save/restore: ok, \(saved.count) bytes, pinned after restore \(restored.metadata.balloons.map(\.isPinned))")
    } catch { print("pinned save/restore: FAILED \(error)") }
    run("unpin", [.unpin(id: ids[0])])
    run("bindForever", [.bindForever(ids: ids)])
    do {
        var noGravity = settings; noGravity.gravity = 0
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(noGravity)], substepsPerFrame: substeps)
        for _ in 0..<60 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let target = frame.metadata.balloons[0].id
        var visible = 0
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.removeBalloon(id: target)], substepsPerFrame: substeps)
        while frame.metadata.balloons.contains(where: { $0.id == target }) && visible < 600 {
            visible += 1; t += dt
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        }
        print("remove with gravity 0: visible while exiting for \(visible) frames")
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(settings)], substepsPerFrame: substeps)
    } catch { print("remove with gravity 0: FAILED \(error)") }
    var frozen = settings; frozen.softness = 0
    run("softness 0", [.applySettings(frozen)], frames: 120)
    run("softness back", [.applySettings(settings)], frames: 120)
    // Natural exit with gravity: a removal sent in a zero-time step (an edit while
    // paused) keeps the balloon where it is; once time runs it leaves the display
    // without jumps, and the published outline matches the snapshot.
    do {
        guard let target = frame.metadata.balloons.last?.id else { throw NSError(domain: "probe", code: 1) }
        func centroid() -> SIMD2<Float>? { frame.metadata.balloons.first { $0.id == target }?.centroid }
        let c0 = centroid()!
        frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [.removeBalloon(id: target)], substepsPerFrame: substeps)
        for _ in 0..<3 { frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let held = centroid().map { simd_distance($0, c0) }
        print("remove in zero-time steps: still shown \(held != nil), moved \(held.map { String(format: "%.4f", $0) } ?? "-") m")
        var visible = 0, maxJump: Float = 0, mismatch: Float = 0, last = centroid() ?? c0
        while let c = centroid(), visible < 900 {
            maxJump = max(maxJump, simd_distance(c, last)); last = c
            if let i = frame.metadata.balloons.firstIndex(where: { $0.id == target }), let v = frame.metadata.balloons[i].vertices.first {
                let p = frame.physicalBoundary(i)[0]
                mismatch = max(mismatch, simd_distance(v, SIMD2(Float(p.x), Float(p.y))))
            }
            visible += 1; t += dt
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        }
        print("remove with gravity: visible while exiting for \(visible) frames, last centroid y \(String(format: "%.3f", last.y)) m, max per-frame move \(String(format: "%.4f", maxJump)) m, outline/snapshot mismatch \(mismatch) m, gone \(centroid() == nil)")
    } catch { print("remove with gravity: FAILED \(error)") }
    exit(0)
}
if args.count > 7 && args[7] == "reqj" {
    // User-requirement measurements (R12 softness extremes, P02 gas cycle, R13/R14 neck)
    // per family on the live route: one balloon alone in an app-like world, gravity 0
    // so floor/ceiling contact cannot confound the shape numbers. Scenarios:
    //   cycle   standard -> squeeze (two windows over the body only, gap 0.6 of its width)
    //           -> deflated -> standard -> MAX -> standard -> deflated -> 25 nozzle puffs
    //   neck0 / neck100   standard -> squeeze -> MAX with neck softness 0 / 100
    //   hsqz / hsqz0 / hsqz100   the same squeeze with the body held (grab, no spin), so
    //           asymmetric shapes cannot rotate their neck into a window
    //   soft0 / soft100   global softness 0 (puffs, MAX, deflates) / 100 (empty, puffs, MAX)
    //   inject  cursor puffs at the vertex farthest from the nozzle (Notes: right head), then 2 s rest
    //   injectn the same puffs through the nozzle (cursor vs nozzle; Notes fill order)
    //   injecthold  Option held 5 s at the inject point from empty, then the same with nozzle placement
    //   injectsave  save mid-puff, restore into a fresh world, compare the continuation
    //   untie   deflate to 2 %, 1.2 %, 0.9 % and then below 0.1 % of standard (Q24)
    //   wrest   gravity on: rest on a window top, drag against a standing window, release (not in the default list)
    //   press<N> / pull<N>   a held normal press (pull) of N newtons 5 mm inside the outline's widest +x point, sent
    //           as the App sends it (grab and surface force on the same body): settle 2 s, hold 4 s, release, 1.5 s
    //           (not in the default list; e.g. BS_REQJ_SCEN=press30,press270 with BS_OUTLINES for a video)
    // BS_REQJ_FAMILIES / BS_REQJ_SCEN select; BS_REQJ_GRAVITY keeps the default gravity
    // (the display is 6 x 4 m, so balloons meet its edges). Writes <out>/reqj-<family>-<scen>.csv and
    // reqj-samples.csv; BS_FRAMES=<dir> renders every 2nd frame to <dir>/<family>-<scen>/.
    typealias P = SIMD2<Double>
    let env = ProcessInfo.processInfo.environment
    let families = (env["BS_REQJ_FAMILIES"] ?? "round,heart,donut,bunny,notes,rabbit-cookie,treble")
        .split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) }
    let scenarios = (env["BS_REQJ_SCEN"] ?? "cycle,neck0,neck100,hsqz,hsqz0,hsqz100,soft0,soft100,inject,untie").split(separator: ",").map(String.init)
    let frameRoot = env["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    let stage = BoardRect(x: 0, y: 0, width: 6, height: 4)
    let home = P(3, 2)
    let fixedS: [Double] = [0.005, 0.010, 0.015, 0.020, 0.030, 0.040, 0.050, 0.060, 0.080, 0.100]
    func stageSnap(_ t: Double, _ w: [WindowObstacle]) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: stage)], windows: w)
    }
    func shoelace(_ l: [P]) -> Double { var a = 0.0; for i in l.indices { let p = l[i], q = l[(i + 1) % l.count]; a += p.x * q.y - q.x * p.y }; return 0.5 * a }
    func rjLoops(_ b: BalloonSnapshot) -> [[P]] {
        var k = 0
        return b.loopSizes.map { n in defer { k += n }; return (0..<n).map { P(Double(b.vertices[k + $0].x), Double(b.vertices[k + $0].y)) } }
    }
    /// Width of the outline across lines perpendicular to `u` at distance s from `base`
    /// (2 mm steps): `chord` is the section through the axis (0 when the axis is outside
    /// the outline there), `extent` the full span of all crossings.
    func profile(_ o: [P], base: P, u: P) -> (s: [Double], chord: [Double], extent: [Double]) {
        let v = P(-u.y, u.x)
        let st = o.map { P(simd_dot($0 - base, u), simd_dot($0 - base, v)) }
        let sMax = st.map(\.x).max() ?? 0
        var ss: [Double] = [], cw: [Double] = [], ew: [Double] = []
        var s = 0.001
        while s < sMax {
            var ts: [Double] = []
            for i in st.indices {
                let a = st[i], b = st[(i + 1) % st.count]
                if (a.x - s) * (b.x - s) < 0 { ts.append(a.y + (s - a.x) / (b.x - a.x) * (b.y - a.y)) }
            }
            let neg = ts.filter { $0 <= 0 }, pos = ts.filter { $0 > 0 }
            var c = 0.0
            if neg.count % 2 == 1, let n = neg.max(), let p = pos.min() { c = p - n }
            ss.append(s); cw.append(c); ew.append(ts.count >= 2 ? ts.max()! - ts.min()! : 0); s += 0.002
        }
        return (ss, cw, ew)
    }
    /// Neck lengths from a profile: lenA = knot to where the section first reaches twice the
    /// narrowest neck section (tube end / flare start); lenB = knot to where it reaches 35 % of
    /// the widest body span.
    func neckLengths(_ pr: (s: [Double], chord: [Double], extent: [Double])) -> (lenA: Double, lenB: Double, wMin: Double, ib: Int) {
        guard !pr.s.isEmpty else { return (0, 0, 0, 0) }
        let ib = pr.extent.indices.max { pr.extent[$0] < pr.extent[$1] }!
        let iB = pr.chord.indices.first { pr.chord[$0] >= 0.35 * pr.extent[ib] } ?? ib
        let lo = pr.s.firstIndex { $0 >= 0.004 } ?? 0
        guard let iMin = (lo...max(lo, iB)).filter({ pr.chord[$0] > 0 }).min(by: { pr.chord[$0] < pr.chord[$1] }) else { return (0, pr.s[iB], 0, ib) }
        let wMin = pr.chord[iMin]
        let iA = (iMin..<pr.s.count).first { pr.chord[$0] >= 2 * wMin } ?? iB
        return (pr.s[iA], pr.s[iB], wMin, ib)
    }
    struct NeckM {
        var lenA = 0.0, lenB = 0.0, wMin = 0.0, wKnot = 0.0, wLip = 0.0, bodyW = 0.0, dip = 0.0, nearRatio = 0.0
        var matLen = 0.0, matMid = 0.0, matEnd = 0.0
        /// Teeth at the neck/body junction: largest outline turning angle (deg) and the number
        /// of vertices turning more than 45 deg, over vertices 4-90 mm from the knot on the body side.
        var jag = 0.0, jagN = 0.0
        /// Vertex of the sharpest turn and its axial distance from the knot (m).
        var jagI = -1, jagS = 0.0
        /// Size of that sharpest junction turn: distance (m) of the vertex from the chord
        /// between its second neighbours (how far the tooth stands out).
        var jagH = 0.0
        /// Mouth fold: largest outline turning angle (deg) over vertices within 15 mm of the knot
        /// midpoint (knot, lips and the mouth's neighbours), and that vertex.
        var knotTurn = 0.0, knotTurnI = -1
        var at: [Double] = []
        var chord: [Double] = []
    }
    /// Neck frame from the outline itself: knot-vertex midpoint, axis toward the midpoint
    /// of the last standard-keyframe neck vertices (the published nozzle axis is not used).
    func neckFrame(_ o: [P], knot: [Int], sides: ([Int], [Int])) -> (base: P, u: P) {
        let base = 0.5 * (o[knot[0]] + o[knot[1]])
        let k = min(sides.0.count, sides.1.count) - 1
        let d = 0.5 * (o[sides.0[k]] + o[sides.1[k]]) - base
        return (base, simd_length(d) > 1e-9 ? d / simd_length(d) : P(0, 1))
    }
    func neckOf(_ o: [P], knot: [Int], sides: ([Int], [Int])) -> NeckM {
        var m = NeckM()
        let (base, u) = neckFrame(o, knot: knot, sides: sides)
        let pr = profile(o, base: base, u: u)
        guard !pr.s.isEmpty else { return m }
        m.wKnot = simd_distance(o[knot[0]], o[knot[1]])
        let L = neckLengths(pr)
        m.lenA = L.lenA; m.lenB = L.lenB; m.wMin = L.wMin; m.bodyW = pr.extent[L.ib]
        func meanW(_ f0: Double, _ f1: Double) -> Double {
            let w = pr.s.indices.filter { pr.s[$0] >= f0 * m.lenA && pr.s[$0] <= f1 * m.lenA && pr.chord[$0] > 0 }.map { pr.chord[$0] }
            return w.isEmpty ? 0 : w.reduce(0, +) / Double(w.count)
        }
        let upper = meanW(0.55, 0.8)
        m.nearRatio = upper > 0 ? meanW(0.15, 0.35) / upper : 0
        // Largest relative narrowing met going from mid-neck up to the widest body section
        // (a "bulge then thinner tube/waist" segmentation shows as a large value).
        var runMax = 0.0
        let lo = pr.s.firstIndex { $0 >= 0.5 * m.lenA } ?? 0
        for i in lo...max(lo, L.ib) where pr.chord[i] > 0 {
            runMax = max(runMax, pr.chord[i]); m.dip = max(m.dip, (runMax - pr.chord[i]) / runMax)
        }
        for i in o.indices {
            let p = o[i], d = simd_distance(p, base)
            guard simd_dot(p - base, u) > 0.004, d < 0.09 else { continue }
            let a = p - o[(i + o.count - 1) % o.count], b = o[(i + 1) % o.count] - p
            let la = simd_length(a), lb = simd_length(b)
            guard la > 1e-9, lb > 1e-9 else { continue }
            let turn = acos(max(-1, min(1, simd_dot(a, b) / (la * lb)))) * 180 / .pi
            if turn > m.jag { m.jagI = i; m.jagS = simd_dot(p - base, u) }
            m.jag = max(m.jag, turn); if turn > 45 { m.jagN += 1 }
        }
        if m.jagI >= 0 {
            let a = o[(m.jagI + o.count - 2) % o.count], b = o[(m.jagI + 2) % o.count], p = o[m.jagI]
            let ab = b - a, l = simd_length(ab)
            m.jagH = l > 1e-9 ? abs((p - a).x * ab.y - (p - a).y * ab.x) / l : simd_distance(p, a)
        }
        for i in o.indices where simd_distance(o[i], base) < 0.015 {
            let a = o[i] - o[(i + o.count - 1) % o.count], b = o[(i + 1) % o.count] - o[i]
            let la = simd_length(a), lb = simd_length(b)
            guard la > 1e-9, lb > 1e-9 else { continue }
            let turn = acos(max(-1, min(1, simd_dot(a, b) / (la * lb)))) * 180 / .pi
            if turn > m.knotTurn { m.knotTurn = turn; m.knotTurnI = i }
        }
        m.at = fixedS.map { s in pr.chord[max(0, min(Int(((s - 0.001) / 0.002).rounded()), pr.s.count - 1))] }
        m.chord = Array(pr.chord.prefix(75))
        let (l, r) = sides
        func arc(_ ids: [Int]) -> Double { zip(ids, ids.dropFirst()).map { simd_distance(o[$0], o[$1]) }.reduce(0, +) }
        if l.count > 1, r.count > 1 {
            m.matLen = 0.5 * (arc(l) + arc(r))
            m.matMid = simd_distance(o[l[l.count / 2]], o[r[r.count / 2]])
            m.matEnd = simd_distance(o[l.last!], o[r.last!])
        }
        return m
    }
    func neck(_ b: BalloonSnapshot, knot: [Int], sides: ([Int], [Int])) -> NeckM {
        var m = neckOf(rjLoops(b)[0], knot: knot, sides: sides)
        m.wLip = Double(b.nozzle.lipWidth)
        return m
    }
    /// The outline vertices forming the neck in the approved standard keyframe (knot to lenA),
    /// one list per side, so the same material can be followed through every state.
    func neckSides(_ a: BalloonMeshAsset) -> ([Int], [Int]) {
        let n = a.loops.first?.count ?? a.vertexCount
        let o = a.keyframes.standard.prefix(n).map { P($0.x, $0.y) }
        let kn = a.nozzle.knot
        let base = 0.5 * (o[kn[0]] + o[kn[1]])
        let u = -P(a.nozzle.axis.x, a.nozzle.axis.y)
        let lenA = neckLengths(profile(o, base: base, u: u)).lenA
        var l: [Int] = [], r: [Int] = []
        var i = kn[1]; while simd_dot(o[i] - base, u) < lenA && l.count < n / 2 { l.append(i); i = (i + 1) % n }
        var j = kn[0]; while simd_dot(o[j] - base, u) < lenA && r.count < n / 2 { r.append(j); j = (j - 1 + n) % n }
        l.append(i); r.append(j)
        return (l, r)
    }
    /// Kabsch rotation of `o` (about its mean) onto `target`; returns the aligned copy.
    func align(_ o: [P], _ target: [P]) -> [P] {
        let n = Double(o.count)
        let co = o.reduce(P(0, 0), +) / n, ct = target.reduce(P(0, 0), +) / n
        var sxy = 0.0, sdot = 0.0
        for i in o.indices { let p = o[i] - co, q = target[i] - ct; sdot += simd_dot(p, q); sxy += p.x * q.y - p.y * q.x }
        let th = atan2(sxy, sdot), c = cos(th), s = sin(th)
        return o.map { let p = $0 - co; return P(c * p.x - s * p.y, s * p.x + c * p.y) + ct }
    }
    /// Local fill progress per vertex group: the outline is aligned onto the keyframe blend at
    /// its own global area progress g; each vertex's progress is its projection between its
    /// deflated and standard keyframe positions (0 deflated, 1 standard).
    func progress(_ o: [P], _ a: BalloonMeshAsset, groups: [[Int]]) -> (g: Double, means: [Double]) {
        let n = o.count
        let D = a.keyframes.deflated.prefix(n).map { P($0.x, $0.y) }, S = a.keyframes.standard.prefix(n).map { P($0.x, $0.y) }
        let Ad = abs(shoelace(D)), As = abs(shoelace(S))
        let g = (abs(shoelace(o)) - Ad) / (As - Ad)
        let al = align(o, zip(D, S).map { $0 + max(0, min(g, 1.5)) * ($1 - $0) })
        let pi = (0..<n).map { i -> Double? in
            let d = S[i] - D[i], l2 = simd_length_squared(d)
            return l2 > 1e-6 ? simd_dot(al[i] - D[i], d) / l2 : nil
        }
        return (g, groups.map { gr in let v = gr.compactMap { pi[$0] }; return v.isEmpty ? .nan : v.reduce(0, +) / Double(v.count) })
    }
    /// The authored path shape (deflated -> standard -> MAX, the uniform goal) with the
    /// outline's own area.
    func uniformOfArea(_ o: [P], _ a: BalloonMeshAsset) -> [P] {
        let n = o.count
        let D = a.keyframes.deflated.prefix(n).map { P($0.x, $0.y) }, S = a.keyframes.standard.prefix(n).map { P($0.x, $0.y) }
        let M = a.keyframes.max.prefix(n).map { P($0.x, $0.y) }
        func path(_ s: Double) -> [P] {
            (0..<n).map { i in
                if s <= 0 {
                    let delta = S[i] - D[i]
                    return D[i] + (s + 1) * delta
                }
                let delta = M[i] - S[i]
                return S[i] + s * delta
            }
        }
        let want = abs(shoelace(o))
        var lo = -1.0, hi = 1.0
        for _ in 0..<40 { let mid = 0.5 * (lo + hi); if abs(shoelace(path(mid))) < want { lo = mid } else { hi = mid } }
        return path(0.5 * (lo + hi))
    }
    /// The same per-vertex progress as `progress`, but aligned onto `uniformOfArea` instead of
    /// the linear area blend: a uniformly filling outline then reads the same progress
    /// everywhere (CSV columns p_<group>). The blend at g is smaller than the uniform shape of
    /// the same area, so `progress` ranks the lobes of a uniform fill by where they lie: with
    /// local fill off, Notes nozzle puffs cross 0.5 as BR 2.10 > BL 2.42 ~ RS 2.42 > LH 2.43 >
    /// RH 2.48 > LS 2.82 s, while the p_ columns cross 0.62 within one frame (2.817-2.833 s).
    func pathProgress(_ o: [P], _ a: BalloonMeshAsset, groups: [[Int]]) -> [Double] {
        let n = o.count
        let D = a.keyframes.deflated.prefix(n).map { P($0.x, $0.y) }, S = a.keyframes.standard.prefix(n).map { P($0.x, $0.y) }
        let al = align(o, uniformOfArea(o, a))
        let pi = (0..<n).map { i -> Double? in
            let d = S[i] - D[i], l2 = simd_length_squared(d)
            return l2 > 1e-6 ? simd_dot(al[i] - D[i], d) / l2 : nil
        }
        return groups.map { gr in let v = gr.compactMap { pi[$0] }; return v.isEmpty ? .nan : v.reduce(0, +) / Double(v.count) }
    }
    func renderPanel(_ f: OwnedWorldFrame, windows: [WindowObstacle], url: URL, label: String, knot: [Int], sides: ([Int], [Int]), ghost: [P]? = nil) {
        // BS_PW=<px>: panel size (default 300). BS_VIEW=<span m>: left panel span (default 1.4 m)
        // around the stage home; BS_VIEW_MEAN=1 centres it on the outline's vertex mean instead.
        let pw = Int(env["BS_PW"] ?? "") ?? 300, header = 30
        guard let ctx = CGContext(data: nil, width: 2 * pw, height: pw + header, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let b = f.metadata.balloons.first else { return }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 2 * pw, height: pw + header))
        ctx.setLineJoin(.round)
        let (base, u) = neckFrame(rjLoops(b)[0], knot: knot, sides: sides)
        // BS_KNOT_ZOOM=<span m>: right panel centred on the knot at that span, with vertex dots
        // and a red ring on every vertex turning more than 150 deg (a fold back along the outline).
        let knotZoom = env["BS_KNOT_ZOOM"].flatMap(Double.init)
        let view = env["BS_VIEW"].flatMap(Double.init)
        let outer = rjLoops(b)[0], mean = outer.reduce(P(0, 0), +) / Double(max(outer.count, 1))
        for (x0, center, span) in [(0, env["BS_VIEW_MEAN"] == nil ? home : mean, view ?? 1.4), (pw, knotZoom == nil ? base + 0.07 * u : base + 0.01 * u, knotZoom ?? 0.22)] {
            let sc = Double(pw) / span
            func pt(_ p: P) -> CGPoint { CGPoint(x: Double(x0) + (p.x - center.x) * sc + Double(pw) / 2, y: (p.y - center.y) * sc + Double(pw) / 2) }
            ctx.saveGState(); ctx.clip(to: CGRect(x: x0, y: 0, width: pw, height: pw))
            for w in windows {
                let r = w.frame, a = pt(P(r.x, r.y)), c = pt(P(r.x + r.width, r.y + r.height))
                ctx.setFillColor(CGColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)); ctx.fill(CGRect(x: a.x, y: a.y, width: c.x - a.x, height: c.y - a.y))
            }
            ctx.beginPath()
            for l in rjLoops(b) { for (i, p) in l.enumerated() { if i == 0 { ctx.move(to: pt(p)) } else { ctx.addLine(to: pt(p)) } }; ctx.closePath() }
            ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 0.45)); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.9))
            ctx.setLineWidth(x0 == 0 ? 1.2 : 1.6); ctx.drawPath(using: .eoFillStroke)
            if let gh = ghost, gh.count > 2 {
                // BS_GHOST=1: the uniform goal of the same area, rigidly fitted (blue): where the
                // outline is outside it that part is ahead of a uniform fill, inside behind.
                ctx.beginPath(); ctx.move(to: pt(gh[0])); for p in gh.dropFirst() { ctx.addLine(to: pt(p)) }; ctx.closePath()
                ctx.setStrokeColor(CGColor(red: 0.1, green: 0.3, blue: 0.95, alpha: 0.9)); ctx.setLineWidth(1); ctx.strokePath()
            }
            if x0 == pw {   // 1 cm scale bar
                ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: Double(x0) + 10, y: 10, width: 0.01 * sc, height: 3))
            }
            if x0 == pw, knotZoom != nil {
                let o = rjLoops(b)[0], n = o.count
                for i in o.indices {
                    let c = pt(o[i])
                    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0.8, alpha: 1)); ctx.fillEllipse(in: CGRect(x: c.x - 1.8, y: c.y - 1.8, width: 3.6, height: 3.6))
                    let a = o[i] - o[(i + n - 1) % n], d = o[(i + 1) % n] - o[i]
                    let la = simd_length(a), ld = simd_length(d)
                    guard la > 1e-9, ld > 1e-9, acos(max(-1, min(1, simd_dot(a, d) / (la * ld)))) * 180 / .pi > 150 else { continue }
                    ctx.setStrokeColor(CGColor(red: 0.9, green: 0, blue: 0, alpha: 1)); ctx.setLineWidth(2)
                    ctx.strokeEllipse(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
                }
            }
            ctx.restoreGState()
        }
        ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)); ctx.fill(CGRect(x: pw - 1, y: 0, width: 2, height: pw))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: pw, width: 2 * pw, height: header))
        let font = CTFontCreateWithName("Menlo" as CFString, 13, nil)
        let attr = NSAttributedString(string: label, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)])
        ctx.textPosition = CGPoint(x: 8, y: Double(pw) + 10); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
    }
    var samples = "family,scenario,label,t,fill,moles,dP,tied,area,lenA,lenB,wMin,wKnot,wLip,bodyW,dip,nearRatio,matLen,matMid,matEnd,jag,jagN,"
        + fixedS.map { "w\(Int(($0 * 1000).rounded()))" }.joined(separator: ",") + ",rigiddev_mm,g,groups,chord2mm\n"
    for shape in families {
        let asset = catalog.first { $0.shape == shape.rawValue }!
        let sides = neckSides(asset), knot = asset.nozzle.knot
        let nOuter = asset.loops.first?.count ?? asset.vertexCount
        let S = asset.keyframes.standard.prefix(nOuter).map { P($0.x, $0.y) }
        let kBase = 0.5 * (S[knot[0]] + S[knot[1]])
        let diag = simd_distance(P(S.map(\.x).min()!, S.map(\.y).min()!), P(S.map(\.x).max()!, S.map(\.y).max()!))
        let inj = shape == .notes ? 115 : S.indices.max { simd_distance(S[$0], kBase) < simd_distance(S[$1], kBase) }!
        // Groups exclude the neck (standard keyframe, within 1.3 lenB of the knot): it is
        // meant to stay nearly unchanged from deflated to standard.
        let lenBStd = neckLengths(profile(S, base: kBase, u: -P(asset.nozzle.axis.x, asset.nozzle.axis.y))).lenB
        let body = Set(S.indices.filter { simd_distance(S[$0], kBase) > 1.3 * lenBStd })
        var groupNames = ["nearInj", "nearNoz"]
        var groups = [S.indices.filter { body.contains($0) && simd_distance(S[$0], S[inj]) < 0.25 * diag },
                      S.indices.filter { body.contains($0) && simd_distance(S[$0], kBase) < 0.35 * diag }]
        if shape == .notes {
            // Lobes of the approved Notes outline by vertex index (standard keyframe).
            let lobes: [(String, [ClosedRange<Int>])] = [("LH", [200...266, 0...49]), ("LS", [50...69, 180...199]), ("BL", [70...79, 165...179]),
                ("BR", [80...89, 150...164]), ("RS", [90...99, 130...149]), ("RH", [100...129])]
            for (name, ranges) in lobes { groupNames.append(name); groups.append(ranges.flatMap { Array($0) }.filter { body.contains($0) }) }
        }
        // Reference rows: the approved keyframes measured the same way.
        for (label, kf) in [("kf-deflated", asset.keyframes.deflated), ("kf-standard", asset.keyframes.standard), ("kf-max", asset.keyframes.max)] {
            let o = kf.prefix(nOuter).map { P($0.x, $0.y) }, m = neckOf(o, knot: knot, sides: sides)
            func fm(_ x: Double) -> String { String(format: "%.5g", x) }
            samples += "\(shape.rawValue),asset,\(label),0,0,0,0,0,"
                + [abs(shoelace(o)), m.lenA, m.lenB, m.wMin, m.wKnot, m.wLip, m.bodyW, m.dip, m.nearRatio, m.matLen, m.matMid, m.matEnd, m.jag, m.jagN].map(fm).joined(separator: ",")
                + "," + m.at.map(fm).joined(separator: ",") + ",nan,nan,," + m.chord.map { String(format: "%.4f", $0) }.joined(separator: " ") + "\n"
        }
        for scen in scenarios {
            var s0 = settings
            if env["BS_REQJ_GRAVITY"] == nil && scen != "wrest" && scen != "wrestn" { s0.gravity = 0 }
            let pressNewtons = (scen.hasPrefix("press") || scen.hasPrefix("pull")) ? Double(scen.drop { !$0.isNumber }) : nil
            if let n = pressNewtons { s0.surfaceForceNewtons = n; s0.surfaceGestureStyle = .normalPress }
            let w = PhysicsWorld.makeSharedWetReferenceFuture(settings: s0, rng: RandomSource(seed: 917),
                birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
                selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
            w.transactionalFrames = true; w.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
            var t = 0.0, n = 0
            var f = try w.stepOwned(realElapsed: 0, obstacles: stageSnap(t, []), commands: catalog.map { .registerMesh($0) }, substepsPerFrame: substeps)
            let neckSoft = ["neck0", "hsqz0"].contains(scen) ? 0.0 : ["neck100", "hsqz100"].contains(scen) ? 100.0 : s0.neckSoftnessDefault(for: shape.rawValue)
            f = try w.stepOwned(realElapsed: 0, obstacles: stageSnap(t, []), commands: [.positionedBirth(shape: shape, color: .ice, decor: .none,
                placement: .init(position: Vector2(x: home.x, y: home.y), layer: .normal, neckSoftnessDefault: neckSoft,
                    sizeScale: s0.sizeScale(for: shape.rawValue), initialFill: 1))], substepsPerFrame: substeps)
            w.setMaterialTailRowCandidateEnabled(true)
            guard let id = f.metadata.balloons.first?.id else { print("\(shape.rawValue) \(scen): no balloon born"); continue }
            // BS_STAGEDUMP=<family>:<scen>:<frame0>-<frame1>[:v1/v2...]: per substep and solver stage, the
            // largest vertex move since the previous stage (mm), its vertex and mass (mg), and the listed
            // vertices' moves; at "0外力" the largest external acceleration |F|/m. Also dumps the masses once.
            var stageFrameNow = -1
            var stagePrev: [Vector2] = []
            if let spec = env["BS_STAGEDUMP"]?.split(separator: ":").map(String.init), spec.count >= 3,
               spec[0] == shape.rawValue || spec[0] == "all", spec[1] == scen {
                let fr = spec[2].split(separator: "-").compactMap { Int($0) }
                let watch = spec.count > 3 ? spec[3].split(separator: "/").compactMap { Int($0) } : []
                let f0 = fr.first ?? 0, f1 = fr.last ?? Int.max
                var dumpedMasses = false
                SoftBalloon.diagnosticAnyStageHook = { name, body in
                    guard stageFrameNow >= f0, stageFrameNow <= f1 else { return }
                    let x = body.positions, m = body.masses
                    if !dumpedMasses {
                        dumpedMasses = true
                        print("stagedump masses mg: " + m.enumerated().map { String(format: "%d:%.1f", $0.offset, $0.element * 1e6) }.joined(separator: " "))
                        // Area push per unit pressure: half chord / mass (mm per mg) at the current outline.
                        do {
                            let next = body.nextVertex
                            var prev = [Int](repeating: -1, count: next.count)
                            for (i, j) in next.enumerated() where j >= 0 && j < prev.count { prev[j] = i }
                            print("stagedump push mm/mg: " + x.indices.map { i -> String in
                                guard prev[i] >= 0, next[i] >= 0, m[i] > 0 else { return "\(i):-" }
                                return String(format: "%d:%.2f", i, 0.5 * x[next[i]].distance(to: x[prev[i]]) * 1000 / (m[i] * 1e6))
                            }.joined(separator: " "))
                        }
                        print(String(format: "stagedump nearest-membrane partition time so far %.2f ms", SoftBalloon.diagnosticNearestMembraneSeconds * 1000))
                        // Regions: kind, vertices (count, first..last), deflated/standard area (mm2).
                        if let rs = try? body.regionSnapshots() {
                            for (k, r) in rs.enumerated() {
                                let ids = r.construction.vertexIDs
                                print(String(format: "stagedump region %d %@ %@ %d verts %d..%d deflated %.0f std %.0f mm2", k, r.construction.name, "\(r.construction.kind)", ids.count, ids.first ?? -1, ids.last ?? -1, r.construction.deflatedArea * 1e6, r.construction.standardArea * 1e6))
                            }
                        }
                        // Topology: outline loops (first-last vertex) and the mouth's vertices.
                        do {
                            var seen = Set<Int>(), loops: [String] = []
                            for s in body.nextVertex.indices where !seen.contains(s) {
                                var v = s, n = 0, lo = s, hi = s
                                while !seen.contains(v) && v >= 0 && n <= x.count { seen.insert(v); lo = min(lo, v); hi = max(hi, v); v = body.nextVertex[v]; n += 1 }
                                loops.append("\(lo)-\(hi) (\(n))")
                            }
                            let nz = body.nozzle
                            print("stagedump topology loops " + loops.joined(separator: ", ") + (nz.map { " mouth rootA \($0.rootA) rootB \($0.rootB) knot \($0.knotA)/\($0.knotB) lips \($0.lipA)/\($0.lipB)" } ?? " no mouth"))
                        }
                        // Mass centre relative to the outer outline's area centroid, along the body axis
                        // (vertex mean -> area centroid, i.e. from the dense neck towards the body).
                        var loop = [0], v = body.nextVertex[0]
                        while v != 0 && v >= 0 && loop.count <= x.count { loop.append(v); v = body.nextVertex[v] }
                        var a2 = 0.0, ac = Vector2.zero
                        for k in loop.indices { let p = x[loop[k]], q = x[loop[(k + 1) % loop.count]]; let c = p.cross(q); a2 += c; ac += (p + q) * c }
                        ac *= 1 / (3 * a2)
                        let vm = x.reduce(Vector2.zero, +) * (1 / Double(x.count))
                        let mt = m.reduce(0, +), com = zip(m, x).reduce(Vector2.zero) { $0 + $1.1 * $1.0 } * (1 / mt)
                        let up = (ac - vm) * (1 / max((ac - vm).length, 1e-9))
                        print(String(format: "stagedump mass centre %@ %.1f mm from the area centroid (%.1f along the body axis); vertex mean %.1f mm; total %.2f g", shape.rawValue,
                            (com - ac).length * 1000, (com - ac).dot(up) * 1000, (vm - ac).length * 1000, mt * 1000))
                    }
                    if name == "0外力" {
                        let fm = body.externalForces
                        var best = 0.0, bi = -1
                        for i in x.indices where m[i] > 0 { let a = fm[i].length / m[i]; if a > best { best = a; bi = i } }
                        let v = body.velocities
                        var vb = 0.0, vi = -1
                        for i in v.indices where v[i].length > vb { vb = v[i].length; vi = i }
                        let ho = PhysicsWorld.diagnosticHandOrientation
                        print(String(format: "stagedump f%d %@ maxacc %.1f m/s2 @v%d (m %.1f mg) maxv %.3f m/s @v%d hand angle %.2f deg rate %.2f rad/s load %.1f rad/s2 torque %.2e cap %.2e grab %.3f N fitted %.2f deg", stageFrameNow, name, best, bi, bi >= 0 ? m[bi] * 1e6 : 0, vb, vi, ho.angle * 180 / .pi, ho.rate, ho.load, ho.torque, ho.cap, PhysicsWorld.diagnosticGrabForce, ho.fitted * 180 / .pi))
                        stagePrev = x; return
                    }
                    guard stagePrev.count == x.count else { stagePrev = x; return }
                    var best = 0.0, bi = -1
                    for i in x.indices { let d = x[i].distance(to: stagePrev[i]); if d > best { best = d; bi = i } }
                    var line = String(format: "stagedump f%d %@ max %.2f mm @v%d (m %.1f mg)", stageFrameNow, name, best * 1000, bi, bi >= 0 ? m[bi] * 1e6 : 0)
                    // Sharpest outline turn after this stage (degrees) and where: which stage folds.
                    do {
                        let next = body.nextVertex
                        var prev = [Int](repeating: -1, count: next.count)
                        for (i, j) in next.enumerated() where j >= 0 && j < prev.count { prev[j] = i }
                        // beyond the turn the deflated keyframe has at that vertex
                        let ref = asset.keyframes.deflated.map { Vector2(x: $0.x, y: $0.y) }
                        func turn(_ p: [Vector2], _ i: Int) -> Double {
                            let a = p[i] - p[prev[i]], b = p[next[i]] - p[i]
                            return abs(atan2(a.x * b.y - a.y * b.x, a.dot(b))) * 180 / .pi
                        }
                        var worst = 0.0, wi = -1
                        for i in x.indices where prev[i] >= 0 && next[i] >= 0 {
                            let t = turn(x, i) - (i < ref.count && ref.count == x.count ? turn(ref, i) : 0)
                            if t > worst { worst = t; wi = i }
                        }
                        line += String(format: " turn %.0f @v%d", worst, wi)
                    }
                    // throat polygon area from the current positions (mm2)
                    if let rs = try? body.regionSnapshots() {
                        for r in rs where "\(r.construction.kind)" == "throat" {
                            let ids = r.construction.vertexIDs
                            var a2 = 0.0
                            for k in ids.indices { let p = x[ids[k]], q = x[ids[(k + 1) % ids.count]]; a2 += p.cross(q) }
                            line += String(format: " thr %.1f", 0.5 * a2 * 1e6)
                        }
                    }
                    // Outline self-crossings after this stage: pairs of non-adjacent edges that
                    // intersect (count, and the first four as first-edge/second-edge vertex pairs).
                    do {
                        let nx = body.nextVertex, nv = x.count
                        func sx(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2) -> Bool {
                            func cr(_ o: Vector2, _ p: Vector2, _ q: Vector2) -> Double { (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x) }
                            let d1 = cr(c, d, a), d2 = cr(c, d, b), d3 = cr(a, b, c), d4 = cr(a, b, d)
                            return (d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0) && d1 != 0 && d2 != 0 && d3 != 0 && d4 != 0
                        }
                        var pairs: [String] = [], count = 0
                        for i in 0..<nv where nx[i] >= 0 {
                            for j in (i + 2)..<max(i + 2, nv) where nx[j] >= 0 && nx[j] != i && nx[i] != j {
                                if sx(x[i], x[nx[i]], x[j], x[nx[j]]) { count += 1; if pairs.count < 4 { pairs.append("\(i)/\(j)") } }
                            }
                        }
                        line += " X\(count)" + (pairs.isEmpty ? "" : "[" + pairs.joined(separator: " ") + "]")
                    }
                    if name == "8终" {
                        line += String(format: " term %@ ccd %.3f mm", body.terminalLastReason, body.terminalLastCCDDisplacement * 1000)
                    }
                    for wv in watch where wv < x.count {
                        let d = x[wv] - stagePrev[wv]
                        // move (mm) and signed turn after the stage (degrees, + toward the body's inside)
                        let a = x[wv] - x[body.prevVertex[wv]], b = x[body.nextVertex[wv]] - x[wv]
                        line += String(format: " v%d(%.2f,%.2f|%+.0f)", wv, d.x * 1000, d.y * 1000, atan2(a.x * b.y - a.y * b.x, a.dot(b)) * 180 / .pi)
                    }
                    if name == "8终" {
                        let v = body.velocities
                        var vb = 0.0, vi = -1
                        for i in v.indices where v[i].length > vb { vb = v[i].length; vi = i }
                        line += String(format: " | maxv %.3f m/s @v%d", vb, vi)
                        // final positions (mm) and edge length to the next vertex (mm) of the watched vertices
                        line += " | pos"
                        for wv in watch where wv < x.count {
                            line += String(format: " v%d(%.2f,%.2f e%.2f)", wv, x[wv].x * 1000, x[wv].y * 1000, x[wv].distance(to: x[body.nextVertex[wv]]) * 1000)
                        }
                        // each region's area / target area (mm2) as last accepted
                        if let rs = try? body.regionSnapshots() {
                            line += " | reg"
                            for (k, r) in rs.enumerated() {
                                line += String(format: " r%d %.0f/%@", k, r.state.area * 1e6, r.state.targetArea.map { String(format: "%.0f", $0 * 1e6) } ?? "-")
                            }
                        }
                    }
                    print(line)
                    // BS_STAGEPOS=<a>-<b>[/<c>-<d>...]: positions (mm, 3 decimals) of those vertex ranges
                    // after every stage, one "stagepos" line per stage (diagnosis of local collapse).
                    if let sp = env["BS_STAGEPOS"] {
                        var pl = String(format: "stagepos f%d %@", stageFrameNow, name)
                        for r in sp.split(separator: "/") {
                            let ab = r.split(separator: "-").compactMap { Int($0) }
                            guard let a = ab.first, let b = ab.last, a <= b else { continue }
                            for v in a...b where v < x.count { pl += String(format: " %d:%.3f,%.3f", v, x[v].x * 1000, x[v].y * 1000) }
                        }
                        print(pl)
                    }
                    stagePrev = x
                }
            } else if env["BS_STAGEDUMP"] != nil { SoftBalloon.diagnosticAnyStageHook = nil }
            let frameDir = frameRoot.map { $0.appendingPathComponent("\(shape.rawValue)-\(scen)", isDirectory: true) }
            if let d = frameDir { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            var csv = "frame,t,phase,fill,moles,dP,tied,layer,area,cx,cy,jump_mm,jumpabs_mm,rigiddev_mm,lenA,lenB,wMin,wKnot,wLip,bodyW,dip,nearRatio,matLen,matMid,matEnd,jag,jagN,"
                + fixedS.map { "w\(Int(($0 * 1000).rounded()))" }.joined(separator: ",") + ",g," + groupNames.joined(separator: ",")
                + ",jagI,jagS_mm,jumpI,shapejump_mm,rot_deg,knotturn,knotturnI,knotface,knotfaceLen_mm,jagH_mm,"
                + groupNames.map { "p_" + $0 }.joined(separator: ",") + ",spike_deg,spikeI,"
                + groupNames.map { "l_" + $0 }.joined(separator: ",") + ",vspike_deg,vspikeI,vspikeH_mm\n"
            var prevO: [P]? = nil, prevC = P(0, 0), refO: [P]? = nil
            var last: (fill: Double, moles: Double, dP: Double, tied: Bool, area: Double, neck: NeckM, dev: Double, g: Double, groups: [Double])? = nil
            var phase = "birth", failure: String? = nil
            // BS_OUTLINES=<dir>: every frame's drawn outline to <dir>/<family>-<scen>.bsol (little-endian
            // binary, read by scripts/dev/visible-spike): header "BSOL1" + exact-boundary flag + nozzle
            // vertices; per frame "FRM1", frame, t, phase, fill, windows (x, y, w, h, corner radius),
            // contact vertices, the physical loops (Float, as published) and the loops the app draws.
            // Exact-boundary assets draw the physical boundary (0 render loops follow); the others are
            // drawn after BalloonRenderer.prepareGeometry's pre-smoothing (2 passes, 0.35, nozzle kept)
            // and Catmull-Rom level 2 (DeflatedRenderSmoothing, app-only and deflated-only, is not applied).
            let outlineHandle: FileHandle? = env["BS_OUTLINES"].flatMap { dir in
                let url = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("\(shape.rawValue)-\(scen).bsol")
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                return try? FileHandle(forWritingTo: url)
            }
            let outlineMesh = outlineHandle == nil || asset.usesNC7OrdinaryExactBoundary ? nil : BalloonRenderMesh.build(asset: asset, level: 2)
            func dumpOutline(_ b: BalloonSnapshot, _ windows: [WindowObstacle]) {
                guard let h = outlineHandle else { return }
                var d = Data()
                func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                if (try? h.offset()) == 0 {
                    d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(outlineMesh == nil ? 1 : 0)
                    i32(asset.nozzle.vertices.count); asset.nozzle.vertices.forEach(i32)
                }
                d.append(contentsOf: Array("FRM1".utf8)); i32(n); f64(t)
                let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
                i32(windows.count); for w in windows { f64(w.frame.x); f64(w.frame.y); f64(w.frame.width); f64(w.frame.height); f64(w.cornerRadius) }
                i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
                i32(b.loopSizes.count); b.loopSizes.forEach(i32); for p in b.vertices { f32(p.x); f32(p.y) }
                if let mesh = outlineMesh, b.selectedHoleRenderPayload == nil, b.vertices.count == asset.vertexCount {
                    var rv = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: windows, indices: [], buildInPlaneNormals: false).vertices
                    mesh.smoothBoundary(&rv, passes: 2, weight: 0.35, skipping: Set(asset.nozzle.vertices))
                    let first = rv.count
                    mesh.appendInserted(to: &rv)
                    var after: [Int: [Int]] = [:]
                    for (k, ip) in mesh.inserted.enumerated() { after[ip.p1, default: []].append(first + k) }
                    i32(mesh.loops.count)
                    var pts: [SIMD2<Float>] = []
                    for loop in mesh.loops {
                        let start = pts.count
                        for k in 0..<loop.count { let v = loop.start + k; pts.append(rv[v].position); for q in after[v] ?? [] { pts.append(rv[q].position) } }
                        i32(pts.count - start)
                    }
                    for p in pts { f32(p.x); f32(p.y) }
                } else { i32(0) }
                h.write(d)
            }
            func record(_ windows: [WindowObstacle]) {
                guard let b = f.metadata.balloons.first(where: { $0.id == id }) else { return }
                dumpOutline(b, windows)
                let ls = rjLoops(b), o = ls[0]
                let area = abs(shoelace(o)) - ls.dropFirst().map { abs(shoelace($0)) }.reduce(0, +)
                let c = o.reduce(P(0, 0), +) / Double(o.count)
                var jump = 0.0, jumpAbs = 0.0, jumpI = -1, shapeJump = 0.0, rot = 0.0
                if let p = prevO, p.count == o.count {
                    for i in o.indices { let d = o[i] - p[i]; jumpAbs = max(jumpAbs, simd_length(d)); let r = simd_length(d - (c - prevC)); if r > jump { jump = r; jumpI = i } }
                    // Shape-only change: the largest move left after the best rigid fit.
                    let al = align(o, p)
                    for i in o.indices { shapeJump = max(shapeJump, simd_distance(al[i], p[i])) }
                    // Whole-body rotation this frame (best rigid fit of the previous outline onto this one), deg.
                    let cp = p.reduce(P(0, 0), +) / Double(p.count)
                    var sxy = 0.0, sdot = 0.0
                    for i in o.indices { let a = p[i] - cp, b = o[i] - c; sdot += simd_dot(a, b); sxy += a.x * b.y - a.y * b.x }
                    rot = atan2(sxy, sdot) * 180 / .pi
                }
                prevO = o; prevC = c
                var dev = Double.nan
                if let r = refO, r.count == o.count { let al = align(o, r); dev = zip(al, r).map { simd_distance($0, $1) }.max()! * 1000 }
                let m = neck(b, knot: knot, sides: sides)
                let pg = o.count == nOuter ? progress(o, asset, groups: groups) : (g: Double.nan, means: groups.map { _ in Double.nan })
                last = (b.fillRatio, b.totalMoles, b.pressureDeltaPa, b.nozzle.isTied, area, m, dev, pg.g, pg.means)
                func fm(_ x: Double) -> String { String(format: "%.5g", x) }
                csv += "\(n),\(String(format: "%.4f", t)),\(phase),\(fm(b.fillRatio)),\(fm(b.totalMoles)),\(fm(b.pressureDeltaPa)),\(b.nozzle.isTied ? 1 : 0),\(b.layer.rawValue),"
                    + [area, c.x, c.y, jump * 1000, jumpAbs * 1000, dev, m.lenA, m.lenB, m.wMin, m.wKnot, m.wLip, m.bodyW, m.dip, m.nearRatio, m.matLen, m.matMid, m.matEnd, m.jag, m.jagN].map(fm).joined(separator: ",")
                    + "," + m.at.map(fm).joined(separator: ",") + "," + fm(pg.g) + "," + pg.means.map(fm).joined(separator: ",")
                // Sharpest junction vertex, its axial distance from the knot (mm), the vertex of the
                // largest jump, and the largest move left after the best rigid fit (shape only).
                csv += "," + [Double(m.jagI), m.jagS * 1000, Double(jumpI), shapeJump * 1000, rot, m.knotTurn, Double(m.knotTurnI)].map(fm).joined(separator: ",")
                // Knot lying flat on a window: vertices within 15 mm of the knot that lie on a
                // flat window face (within 0.05 mm), and the outline length they span along
                // it (edges with both ends on the same face), mm.
                var kfN = 0.0, kfLen = 0.0
                do {
                    let base = neckFrame(o, knot: knot, sides: sides).base
                    func face(_ p: P) -> Int? {
                        for (wi, w) in windows.enumerated() {
                            let r = w.frame, tol = 5e-5
                            if p.y > r.minY && p.y < r.maxY {
                                if abs(p.x - r.minX) < tol { return wi * 4 }
                                if abs(p.x - r.maxX) < tol { return wi * 4 + 1 }
                            }
                            if p.x > r.minX && p.x < r.maxX {
                                if abs(p.y - r.minY) < tol { return wi * 4 + 2 }
                                if abs(p.y - r.maxY) < tol { return wi * 4 + 3 }
                            }
                        }
                        return nil
                    }
                    for i in o.indices where simd_distance(o[i], base) < 0.015 {
                        guard let fi = face(o[i]) else { continue }
                        kfN += 1
                        let j = (i + 1) % o.count
                        if simd_distance(o[j], base) < 0.015, face(o[j]) == fi { kfLen += simd_distance(o[i], o[j]) }
                    }
                }
                csv += "," + [kfN, kfLen * 1000, m.jagH * 1000].map(fm).joined(separator: ",")
                // Bias-free lobe progress (see `pathProgress`).
                let pp = o.count == nOuter ? pathProgress(o, asset, groups: groups) : groups.map { _ in Double.nan }
                csv += "," + pp.map(fm).joined(separator: ",")
                // Whole-outline spike: the largest turn of the outline at a vertex beyond the turn the
                // authored (uniform, same area) outline has at that vertex, degrees.
                do {
                    var worst = 0.0, worstI = -1.0
                    if o.count == nOuter {
                        let u = uniformOfArea(o, asset), m = o.count
                        func turn(_ l: [P], _ i: Int) -> Double {
                            let a = l[i] - l[(i + m - 1) % m], b = l[(i + 1) % m] - l[i]
                            return abs(atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))) * 180 / .pi
                        }
                        for i in 0..<m { let e = turn(o, i) - turn(u, i); if e > worst { worst = e; worstI = Double(i) } }
                    }
                    csv += "," + fm(worst) + "," + fm(worstI)
                }
                // Lobe stretch: each group's own outline length (edges with both ends in it) between
                // its deflated (0) and standard (1) lengths. Unlike p_ it does not depend on where the
                // lobe sits, so a closed lobe carried outward by the parts before it reads as closed.
                do {
                    let m = o.count
                    func length(_ l: [P], _ g: [Int]) -> Double {
                        let inside = Set(g)
                        return g.reduce(0.0) { s, i in inside.contains((i + 1) % m) ? s + simd_distance(l[i], l[(i + 1) % m]) : s }
                    }
                    let D = asset.keyframes.deflated.prefix(m).map { P($0.x, $0.y) }, S = asset.keyframes.standard.prefix(m).map { P($0.x, $0.y) }
                    let ls = groups.map { g -> Double in
                        guard o.count == nOuter, D.count == m, S.count == m else { return .nan }
                        let d = length(D, g), s = length(S, g)
                        return s - d > 1e-9 ? (length(o, g) - d) / (s - d) : .nan
                    }
                    csv += "," + ls.map(fm).joined(separator: ",")
                }
                // Visible spike: spike_deg measures the turn between the two edges at a vertex, so a
                // fold of a 0.06 mm edge reads as 180 deg although nothing shows. Here each arm is
                // the outline point a fixed arc length away (BS_VSPIKE_MM, 2 mm by default, about
                // the size of a screen pixel or two), the authored same-area outline's turn measured
                // the same way is subtracted, and the corner's height (distance of the vertex from
                // the chord of the two arm points, mm) gives its size.
                do {
                    var worst = 0.0, worstI = -1.0, worstH = 0.0
                    if o.count == nOuter {
                        let u = uniformOfArea(o, asset), m = o.count
                        let s = (env["BS_VSPIKE_MM"].flatMap(Double.init) ?? 2) / 1000
                        func arm(_ l: [P], _ i: Int, _ dir: Int) -> P {
                            var acc = 0.0, j = i
                            for _ in 0..<m {
                                let k = (j + dir + m) % m, e = simd_distance(l[j], l[k])
                                if acc + e >= s { return l[j] + (l[k] - l[j]) * ((s - acc) / max(e, 1e-12)) }
                                acc += e; j = k
                            }
                            return l[j]
                        }
                        func vturn(_ l: [P], _ i: Int) -> (Double, Double) {
                            let a = arm(l, i, -1), b = arm(l, i, 1), p = l[i]
                            let da = p - a, db = b - p
                            let t = abs(atan2(da.x * db.y - da.y * db.x, simd_dot(da, db))) * 180 / .pi
                            let ab = b - a, lab = simd_length(ab)
                            let h = lab > 1e-12 ? abs((p - a).x * ab.y - (p - a).y * ab.x) / lab : simd_distance(p, a)
                            return (t, h)
                        }
                        for i in 0..<m {
                            let (t, h) = vturn(o, i), e = t - vturn(u, i).0
                            if e > worst { worst = e; worstI = Double(i); worstH = h }
                        }
                    }
                    csv += "," + fm(worst) + "," + fm(worstI) + "," + fm(worstH * 1000)
                }
                csv += "\n"
                if let d = frameDir, n % 2 == 0 {
                    let ghost = env["BS_GHOST"] != nil && o.count == nOuter ? align(uniformOfArea(o, asset), o) : nil
                    renderPanel(f, windows: windows, url: d.appendingPathComponent(String(format: "%05d.png", n / 2)),
                        label: (env["BS_LABEL"].map { $0 + "  " } ?? "") + String(format: "%@ %@ %@ t=%5.2f fill=%.2f", shape.rawValue, scen, phase, t, b.fillRatio), knot: knot, sides: sides, ghost: ghost)
                }
            }
            func sample(_ label: String) {
                guard let s = last else { return }
                let m = s.neck
                func fm(_ x: Double) -> String { String(format: "%.5g", x) }
                samples += "\(shape.rawValue),\(scen),\(label),\(fm(t)),\(fm(s.fill)),\(fm(s.moles)),\(fm(s.dP)),\(s.tied ? 1 : 0),"
                    + [s.area, m.lenA, m.lenB, m.wMin, m.wKnot, m.wLip, m.bodyW, m.dip, m.nearRatio, m.matLen, m.matMid, m.matEnd, m.jag, m.jagN].map(fm).joined(separator: ",")
                    + "," + m.at.map(fm).joined(separator: ",") + "," + fm(s.dev) + "," + fm(s.g) + ","
                    + zip(groupNames, s.groups).map { "\($0)=\(fm($1))" }.joined(separator: " ") + "," + m.chord.map { String(format: "%.4f", $0) }.joined(separator: " ") + "\n"
            }
            func run(_ label: String, _ frames: Int, _ first: [WorldCommand] = [], windows: (Int) -> [WindowObstacle] = { _ in [] }) {
                guard failure == nil else { return }
                phase = label
                for k in 0..<frames {
                    t += dt; n += 1
                    stageFrameNow = n
                    let ws = windows(k)
                    do { f = try w.stepOwned(realElapsed: dt, obstacles: stageSnap(t, ws), commands: k == 0 ? first : [], substepsPerFrame: substeps) }
                    catch { failure = "\(label) frame \(k): \(error)"; return }
                    record(ws)
                }
            }
            func inflate(_ mode: InflateMode, cursor: Vector2? = nil) -> [WorldCommand] { [.inflate(id: id, mode: mode, cursor: cursor)] }
            func squeeze(held: Bool = false) {
                // Two full-height windows close in from both sides to 0.6 of the outline's
                // width around its bounding-box centre; the neck hangs free between them.
                // Retreat is switched off for this balloon (the per-balloon option), or the
                // default thresholds move it behind the windows before the neck is loaded.
                // held: the body is grabbed (spin while grabbed off) so asymmetric shapes do
                // not turn their neck into a window; released after the retract.
                guard let b = f.metadata.balloons.first else { return }
                run("noRetreat", 1, [.setRetreatDisabled(id: id, disabled: true)])
                let o = rjLoops(b)[0]
                if held {
                    // BS_REQJ_SPIN=1: leave spin while grabbed on (diagnosis: no orientation hold torque).
                    var noSpin = s0; noSpin.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: false, allowSpinWhileGrabbed: env["BS_REQJ_SPIN"] == "1")
                    let c = o.reduce(P(0, 0), +) / Double(o.count), g = o[inj] + 0.35 * (c - o[inj])
                    run("grab", 1, [.applySettings(noSpin), .grabBegin(id: id, worldPoint: Vector2(x: g.x, y: g.y))])
                }
                defer { if held { run("release", 1, [.grabEnd]) } }
                let x0 = o.map(\.x).min()!, x1 = o.map(\.x).max()!
                let cx = 0.5 * (x0 + x1), half = 0.3 * (x1 - x0)
                let l0 = x0 - 0.03, r0 = x1 + 0.03, vl = (cx - half - l0) / 1.5, vr = (cx + half - r0) / 1.5
                func pair(_ l: Double, _ r: Double, _ ul: Double, _ ur: Double) -> [WindowObstacle] {
                    [WindowObstacle(id: 1, frame: BoardRect(x: l - 1, y: -1, width: 1, height: 6), previousFrame: BoardRect(x: l - ul * dt - 1, y: -1, width: 1, height: 6),
                        velocity: Vector2(x: ul, y: 0), layer: .normal, cornerRadius: 10 / pointsPerMeter),
                     WindowObstacle(id: 3, frame: BoardRect(x: r, y: -1, width: 1, height: 6), previousFrame: BoardRect(x: r - ur * dt, y: -1, width: 1, height: 6),
                        velocity: Vector2(x: ur, y: 0), layer: .normal, cornerRadius: 10 / pointsPerMeter)]
                }
                run("squeeze", 90, windows: { k in pair(l0 + vl * dt * Double(k + 1), r0 + vr * dt * Double(k + 1), vl, vr) })
                let lh = l0 + vl * 1.5, rh = r0 + vr * 1.5
                run("hold", 120, windows: { _ in pair(lh, rh, 0, 0) })
                sample("sqz")
                run("retract", 60, windows: { k in pair(lh - 0.3 * dt * Double(k + 1), rh + 0.3 * dt * Double(k + 1), -0.3, 0.3) })
            }
            func puffs(_ count: Int, _ label: String, cursor: (() -> Vector2?)? = nil) {
                for k in 0..<count { run(label, 24, inflate(.once, cursor: cursor?())); sample("\(label)\(k + 1)") }
            }
            switch scen {
            case "cycle":
                run("settle", 90); sample("std0")
                squeeze(); run("settle2", 90); sample("std0b")
                run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                run("toStd", 180, inflate(.toStandard)); sample("std1")
                run("toMax", 300, inflate(.toMax)); sample("max")
                run("backStd", 240, inflate(.toStandard)); sample("std2")
                run("backEmpty", 180, inflate(.toEmpty)); sample("def2")
                puffs(25, "puff")
            case "neck0", "neck100":
                run("settle", 90); sample("std0")
                squeeze(); run("settle2", 90)
                run("toMax", 300, inflate(.toMax)); sample("max")
            case "hsqz", "hsqz0", "hsqz100":
                run("settle", 90); sample("std0")
                squeeze(held: true); run("settle2", 90); sample("std0b")
            case "soft0":
                var hard = s0; hard.softness = 0
                run("settle", 60)
                run("rigid", 60, [.applySettings(hard)]); sample("ref")
                refO = f.metadata.balloons.first.map { rjLoops($0)[0] }
                puffs(3, "puff")
                run("toMax", 120, inflate(.toMax)); sample("max")
                for k in 0..<3 { run("deflate", 30, inflate(.deflateOnce)); sample("deflate\(k + 1)") }
                run("toEmpty", 120, inflate(.toEmpty)); sample("empty")
                // Leave rigid mode at the standard gas amount, then enter it again.
                run("refill", 120, inflate(.toStandard)); sample("refilled")
                run("back50", 120, [.applySettings(s0)]); sample("back50")
                run("again0", 120, [.applySettings(hard)]); sample("again0")
                // Leave rigid mode while the frozen form holds no gas (shape and gas differ).
                run("empty0", 120, inflate(.toEmpty)); sample("empty0")
                run("leave50", 120, [.applySettings(s0)]); sample("leave50")
            case "soft0up":
                // The opposite mismatch (not in the default list): five puffs while rigid,
                // then softness back to the default; the body should grow to the gas
                // equilibrium over the transition time.
                var hard = s0; hard.softness = 0
                run("settle", 60)
                run("rigid", 60, [.applySettings(hard)]); sample("ref")
                refO = f.metadata.balloons.first.map { rjLoops($0)[0] }
                puffs(5, "puff")
                run("leave50", 120, [.applySettings(s0)]); sample("leave50")
            case "soft100":
                // BS_REQJ_SOFT=<s>: run the same sequence at another global softness (default 100).
                var limp = s0; limp.softness = env["BS_REQJ_SOFT"].flatMap(Double.init) ?? 100
                run("settle", 60); sample("std0")
                run("limp", 120, [.applySettings(limp)]); sample("s100std")
                run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                puffs(25, "puff")
                run("toMax", 300, inflate(.toMax)); sample("max")
                // Against the approved MAX keyframe: area ratio, gauge pressure, and the outline's
                // largest distance from the keyframe after a rigid fit (devRigid) and after also
                // scaling it to the keyframe's area (devShape: shape only, e.g. boxy heads).
                func vsMax(_ label: String) {
                    guard let b = f.metadata.balloons.first else { return }
                    let ls = rjLoops(b), o = ls[0]
                    let kl = asset.loops.map { l in (l.start..<(l.start + l.count)).map { P(asset.keyframes.max[$0].x, asset.keyframes.max[$0].y) } }
                    let k = asset.keyframes.max.prefix(nOuter).map { P($0.x, $0.y) }
                    let a = abs(shoelace(o)) - ls.dropFirst().map { abs(shoelace($0)) }.reduce(0, +)
                    let ak = kl.isEmpty ? abs(shoelace(k)) : abs(shoelace(kl[0])) - kl.dropFirst().map { abs(shoelace($0)) }.reduce(0, +)
                    guard o.count == k.count, a > 0, ak > 0 else { return }
                    let rigid = zip(align(o, k), k).map { simd_distance($0, $1) }.max()!
                    let c = o.reduce(P(0, 0), +) / Double(o.count), s = (ak / a).squareRoot()
                    let d = zip(align(o.map { c + s * ($0 - c) }, k), k).map { simd_distance($0, $1) }
                    let only = d.max()!
                    // The same shape-only distances over the body alone (the neck and the tied
                    // knot excluded, as in the fill groups): largest and RMS.
                    let bd = d.indices.filter { body.contains($0) }.map { d[$0] }
                    let bodyMax = bd.max() ?? .nan, bodyRMS = bd.isEmpty ? .nan : (bd.map { $0 * $0 }.reduce(0, +) / Double(bd.count)).squareRoot()
                    print(String(format: "%@ soft100 %@: area/kfmax %.4f dP %.1f Pa devRigid %.1f mm devShape %.1f mm devBody %.1f mm rmsBody %.2f mm",
                        shape.rawValue, label, a / ak, b.pressureDeltaPa, rigid * 1000, only * 1000, bodyMax * 1000, bodyRMS * 1000))
                }
                vsMax("max")
                // Gas beyond the MAX amount: the zero-tension shape should stop at the limit.
                for k in 0..<6 { run("over", 24, inflate(.once)); sample("over\(k + 1)"); vsMax("over\(k + 1)") }
            case "inject":
                var atCursor = s0; atCursor.inflatePlacement = .cursor
                run("settle", 60, [.applySettings(atCursor)])
                run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                puffs(25, "cpuff", cursor: {
                    guard let b = f.metadata.balloons.first else { return nil }
                    let o = rjLoops(b)[0], c = o.reduce(P(0, 0), +) / Double(o.count), p = o[inj] + 0.25 * (c - o[inj])
                    return Vector2(x: p.x, y: p.y)
                })
                run("rest", 120); sample("rest2s")
            case "injectn":
                // The same puffs through the nozzle (the inject comparison and the Notes order).
                run("settle", 60)
                run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                puffs(25, "npuff")
                run("rest", 120); sample("rest2s")
            case "injecthold":
                // Option held at the cursor (inject point) for 5 s from empty, rest, then the
                // same hold with nozzle placement (the app's hold path, re-sent every frame).
                func holdAt(_ label: String, _ placement: GasPlacement) {
                    var s = s0; s.inflatePlacement = placement
                    run("place", 1, [.applySettings(s)])
                    run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                    for k in 0..<300 {
                        guard let b = f.metadata.balloons.first else { break }
                        let o = rjLoops(b)[0], c = o.reduce(P(0, 0), +) / Double(o.count), p = o[inj] + 0.25 * (c - o[inj])
                        run(label, 1, [.inflateHoldBegin(id: id, deflate: false, cursor: Vector2(x: p.x, y: p.y))])
                        if k % 60 == 59 { sample("\(label)\(k / 60 + 1)s") }
                    }
                    run("holdEnd", 1, [.inflateHoldEnd])
                    run("rest", 120); sample("\(label)rest2s")
                }
                holdAt("choldpuff", .cursor)
                holdAt("nholdpuff", .nozzle)
            case "injectsave":
                // Save in the middle of a nozzle puff (the local fill lagging), restore into a
                // fresh world and step both: the continuation should match.
                run("settle", 60)
                run("toEmpty", 180, inflate(.toEmpty)); sample("def")
                // BS_SAVE_PUFFS: whole puffs before the one saved in its middle (default 5).
                puffs(Int(env["BS_SAVE_PUFFS"] ?? "") ?? 5, "npuff")
                run("midpuff", 4, inflate(.once))
                do {
                    let saved = try w.captureOwnedCheckpoint()
                    let copy = PhysicsWorld.makeSharedWetReferenceFuture(settings: s0, rng: RandomSource(seed: 917),
                        birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
                        selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
                    copy.transactionalFrames = true; copy.numericalContactMetersPerPixel = w.numericalContactMetersPerPixel
                    var g = try copy.restoreOwnedCheckpoint(saved, obstacles: stageSnap(t, []), assets: catalog)
                    var maxDiff = 0.0, firstDiff = 0.0
                    for k in 0..<90 {
                        t += dt; n += 1
                        f = try w.stepOwned(realElapsed: dt, obstacles: stageSnap(t, []), commands: [], substepsPerFrame: substeps)
                        g = try copy.stepOwned(realElapsed: dt, obstacles: stageSnap(t, []), commands: [], substepsPerFrame: substeps)
                        guard let a = f.metadata.balloons.first, let b = g.metadata.balloons.first, a.vertices.count == b.vertices.count else { continue }
                        let d = zip(a.vertices, b.vertices).map { Double(simd_distance($0, $1)) }.max() ?? 0
                        maxDiff = max(maxDiff, d); if k == 0 { firstDiff = d }
                    }
                    print("\(shape.rawValue) injectsave: saved \(saved.count) bytes mid-puff; restored outline vs continued: first frame \(String(format: "%.4f", firstDiff * 1000)) mm, max over 90 frames \(String(format: "%.4f", maxDiff * 1000)) mm")
                } catch { print("\(shape.rawValue) injectsave: FAILED \(error)") }
            case "wrest", "wrestn":
                // Gravity on (BS_REQJ_GRAVITY not needed): the balloon falls 0.15 m onto a static
                // window top and rests there 4 s, is grabbed and dragged right against a tall static
                // window standing on that one (0.6 m/s for 1 s, 0.1 m past contact), held 1 s,
                // released, 2 s rest. Retreat off. Prints per-phase jumps, teeth, the resting
                // jitter and the drag lag.
                guard let b0 = f.metadata.balloons.first else { break }
                let o0 = rjLoops(b0)[0]
                let x0 = o0.map(\.x).min()!, x1 = o0.map(\.x).max()!, y0 = o0.map(\.y).min()!
                let top = y0 - 0.15
                let shelf = WindowObstacle(id: 5, frame: BoardRect(x: x0 - 0.4, y: top - 0.5, width: x1 - x0 + 1.4, height: 0.5),
                    layer: .normal, cornerRadius: 10 / pointsPerMeter)
                let wall = WindowObstacle(id: 6, frame: BoardRect(x: x1 + 0.25, y: top - 0.05, width: 0.6, height: 2.0),
                    layer: .normal, cornerRadius: 10 / pointsPerMeter)
                let ws: (Int) -> [WindowObstacle] = { _ in [shelf, wall] }
                // (Window penetration is not measured: the published outline is already projected.)
                var gx = Double.nan
                var stats: [(String, Double, Double, Int, Double, Double)] = []   // phase, max jump, max shape jump, teeth, mean centroid move, mean drag lag
                func centroid() -> P { f.metadata.balloons.first.map { b in rjLoops(b)[0].reduce(P(0, 0), +) / Double(rjLoops(b)[0].count) } ?? P(0, 0) }
                func phaseRun(_ label: String, _ frames: Int, _ cmds: (Int) -> [WorldCommand]) {
                    var jMax = 0.0, sMax = 0.0, teeth = 0, cMove = 0.0, lag = 0.0
                    for k in 0..<frames {
                        let c0 = centroid()
                        run(label, 1, cmds(k), windows: ws)
                        let c1 = centroid()
                        cMove += simd_distance(c1, c0)
                        if gx.isFinite { lag += gx - c1.x }
                        if let l = csv.split(separator: "\n").last?.split(separator: ",", omittingEmptySubsequences: false) {
                            jMax = max(jMax, Double(l[11]) ?? 0); if (Double(l[25]) ?? 0) > 150 { teeth += 1 }
                            sMax = max(sMax, Double(l[l.count - 7]) ?? 0)   // shapejump_mm
                        }
                    }
                    let nf = Double(max(frames, 1))
                    stats.append((label, jMax, sMax, teeth, cMove / nf, lag / nf))
                }
                phaseRun("noRetreat", 1) { _ in [.setRetreatDisabled(id: id, disabled: true)] }
                phaseRun("fall", 120) { _ in [] }
                phaseRun("rest", 120) { _ in [] }
                sample("rest")
                // BS_REQJ_GRABAT=area: grab at the outline's area centroid instead of the vertex mean
                // (near the knot on the densely sampled NC7 necks); the lag is still from the vertex mean.
                let c = env["BS_REQJ_GRABAT"] == "area"
                    ? f.metadata.balloons.first.map { b in let a = areaCentroid(rjLoops(b)[0].map { SIMD2(Double($0.x), Double($0.y)) }); return P(a.x, a.y) } ?? centroid()
                    : centroid()
                // wrestn: the same with "no spin while grabbed" / "no rotation while moving" (hand-orientation hold).
                var noSpinW = s0; noSpinW.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)
                phaseRun("grab", 1) { _ in (scen == "wrestn" ? [.applySettings(noSpinW)] : []) + [.grabBegin(id: id, worldPoint: Vector2(x: c.x, y: c.y))] }
                gx = c.x
                phaseRun("drag", 60) { _ in gx += 0.6 * dt; return [.grabMove(worldPoint: Vector2(x: gx, y: c.y))] }
                phaseRun("press", 60) { _ in [.grabMove(worldPoint: Vector2(x: gx, y: c.y))] }
                sample("press")
                gx = .nan
                phaseRun("release", 1) { _ in [.grabEnd] }
                phaseRun("after", 120) { _ in [] }
                sample("after")
                for s in stats where s.0 != "noRetreat" && s.0 != "grab" && s.0 != "release" {
                    print(String(format: "%@ wrest %@: jump max %.1f mm, shape-only %.1f mm, teeth %d, mean centroid move %.3f mm/frame",
                        shape.rawValue, s.0, s.1, s.2, s.3, s.4 * 1000)
                        + (s.0 == "drag" || s.0 == "press" ? String(format: ", mean lag behind the cursor %.1f mm", s.5 * 1000) : ""))
                }
            case "untie":
                run("settle", 60)
                run("deflate0", 30, inflate(.deflateOnce)); sample("d0")
                let f1 = last?.fill ?? 1, vStd = s0.singleDeflateVolume / max(1 - f1, 1e-6)
                var s1 = s0; s1.singleDeflateVolume = max(f1 - 0.02, 0) * vStd
                run("set1", 1, [.applySettings(s1)])
                run("to2pct", 90, inflate(.deflateOnce)); sample("at2pct")
                var s12 = s0; s12.singleDeflateVolume = 0.008 * vStd
                run("set12", 1, [.applySettings(s12)])
                run("to12pct", 90, inflate(.deflateOnce)); sample("at12pct")
                var s09 = s0; s09.singleDeflateVolume = 0.003 * vStd
                run("set09", 1, [.applySettings(s09)])
                run("to09pct", 90, inflate(.deflateOnce)); sample("at09pct")
                var s2 = s0; s2.singleDeflateVolume = 0.012 * vStd
                run("set2", 1, [.applySettings(s2)])
                run("toNearEmpty", 90, inflate(.deflateOnce)); sample("nearEmpty")
                run("set3", 1, [.applySettings(s0)])
                run("reinflate", 60, inflate(.once)); sample("reinflated")
            case _ where pressNewtons != nil:
                run("settle", 120); sample("std0")
                guard let b = f.metadata.balloons.first else { break }
                let o = rjLoops(b)[0]
                let v = o.indices.max { o[$0].x < o[$1].x }!
                let pt = Vector2(x: o[v].x - 0.005, y: o[v].y)
                run(scen.hasPrefix("pull") ? "pull" : "press", 240, [.grabBegin(id: id, worldPoint: pt),
                    .surfaceForceBegin(id: id, worldPoint: pt, mode: scen.hasPrefix("pull") ? .pull : .press, boosted: false)])
                sample("held")
                run("released", 90, [.surfaceForceEnd, .grabEnd]); sample("after")
            default:
                print("unknown scenario \(scen)")
            }
            try csv.write(to: out.appendingPathComponent("reqj-\(shape.rawValue)-\(scen).csv"), atomically: true, encoding: .utf8)
            print("\(shape.rawValue) \(scen): \(n) frames\(failure.map { ", FAILED " + $0 } ?? "")")
            if SoftBalloon.membraneBendLimit > 0 {
                let top = SoftBalloon.diagnosticBendLimitVertices.sorted { $0.value.count > $1.value.count }.prefix(16)
                print("\(shape.rawValue) \(scen): bend limit moved \(SoftBalloon.diagnosticBendLimitMoves) vertex steps, \(SoftBalloon.diagnosticBendLimitUndone) calls undone; over cap by vertex "
                    + top.map { String(format: "v%d:%d(%.0f/%.0f%@)", $0.key, $0.value.count, $0.value.turn, $0.value.goal, $0.value.pressed ? "p" : "") }.joined(separator: " "))
                SoftBalloon.diagnosticBendLimitMoves = 0; SoftBalloon.diagnosticBendLimitUndone = 0; SoftBalloon.diagnosticBendLimitVertices = [:]
            }
        }
    }
    try samples.write(to: out.appendingPathComponent("reqj-samples.csv"), atomically: true, encoding: .utf8)
    exit(0)
}
let settled = outlines(frame)
let widths = settled.map { bounds($0.outline).width }
let combined = widths.reduce(0, +)
let leftMost = settled.map { bounds($0.outline).minX }.min()!

let windowWidth = 1.0
var windowX = leftMost - 0.03 - windowWidth          // window minX
let targetMaxX = display.maxX - gapFraction * combined
print(String(format: "widths %@ combined %.3f m; window right edge %.3f -> %.3f (gap %.3f m)",
    widths.map { String(format: "%.3f", $0) }.joined(separator: ","), combined, windowX + windowWidth, targetMaxX, display.maxX - targetMaxX))

// Video frames (BS_FRAMES=<dir>): the press region, filled outlines (holes via
// even-odd), window and ceiling, with a label, time, overlap and recent jumps.
let videoDir = ProcessInfo.processInfo.environment["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
let videoLabel = ProcessInfo.processInfo.environment["BS_LABEL"] ?? ""
var videoFrame = 0, lastPop = (frames: 0, size: 0.0)
func renderVideoFrame(_ f: OwnedWorldFrame, window: BoardRect, time: Double, overlapPt2: Double, jumpPt: Double) {
    guard let dir = videoDir else { return }
    let x0 = 2.2, y0 = 0.0, scale = 760.0, w = 852, h = 380, header = 44
    guard let ctx = CGContext(data: nil, width: w, height: h + header, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h + header))
    ctx.setLineJoin(.round)
    func pt(_ p: Vector2) -> CGPoint { CGPoint(x: (p.x - x0) * scale, y: (p.y - y0) * scale) }
    func rect(_ r: BoardRect) -> CGRect { CGRect(x: (r.x - x0) * scale, y: (r.y - y0) * scale, width: r.width * scale, height: r.height * scale) }
    ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
    for c in ceiling { ctx.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1)); ctx.fill(rect(c.frame)) }
    ctx.setFillColor(CGColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)); ctx.fill(rect(window))
    for b in f.metadata.balloons {
        ctx.beginPath()
        var k = 0
        for n in b.loopSizes {
            for i in 0..<n { let v = b.vertices[k + i]; let q = pt(Vector2(x: Double(v.x), y: Double(v.y)))
                if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }
            ctx.closePath(); k += n
        }
        let c: CGColor = b.shape == .round ? CGColor(red: 0.2, green: 0.35, blue: 0.95, alpha: 0.45) : CGColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 0.45)
        ctx.setFillColor(c); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)); ctx.setLineWidth(1.2)
        ctx.drawPath(using: .eoFillStroke)
    }
    ctx.restoreGState()
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: h, width: w, height: header))
    if jumpPt > 10 { lastPop = (30, jumpPt) } else if lastPop.frames > 0 { lastPop.frames -= 1 }
    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ color: CGColor) {
        let font = CTFontCreateWithName("PingFang SC" as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
        ctx.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
    }
    let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    text(videoLabel, 10, Double(h) + 14, 17, white)
    text(String(format: "t=%.2f s   重叠 %4.0f pt²", time, overlapPt2), Double(w) - 330, Double(h) + 14, 15,
         overlapPt2 > 50 ? CGColor(red: 1, green: 0.75, blue: 0.3, alpha: 1) : white)
    if lastPop.frames > 0 { text(String(format: "单帧跳动 %.0f pt", lastPop.size), Double(w) - 120, Double(h) + 14, 15, CGColor(red: 1, green: 0.3, blue: 0.3, alpha: 1)) }
    videoFrame += 1
    guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(String(format: "%04d.png", videoFrame)) as CFURL,
        UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}
// Seam roughness: for every outer-loop vertex touching the peer (inside it or
// within 3 mm of its outer loop), the signed distance s_i of the vertex from
// the chord of its two neighbours is a local curvature; a smooth seam keeps s
// nearly constant, zigzag teeth alternate it. jag_i = |s_i - (s_{i-1}+s_{i+1})/2|.
// Hole loops (Donut) are measured over all their vertices. Hold phase only.
var seamJag = (sum: 0.0, n: 0, max: 0.0), holeJag = (sum: 0.0, n: 0, max: 0.0)
let outlineDump = ProcessInfo.processInfo.environment["BS_OUTLINES"]
var outlineText = ""
func loops(_ b: BalloonSnapshot) -> [[Vector2]] {
    var k = 0
    return b.loopSizes.map { n in defer { k += n }; return (0..<n).map { Vector2(x: Double(b.vertices[k + $0].x), y: Double(b.vertices[k + $0].y)) } }
}
func signedChord(_ l: [Vector2], _ i: Int) -> Double {
    let a = l[(i + l.count - 1) % l.count], b = l[(i + 1) % l.count], c = b - a
    let len = c.length
    return len > 1e-12 ? (c.x * (l[i].y - a.y) - c.y * (l[i].x - a.x)) / len : 0
}
func jag(_ l: [Vector2], _ i: Int) -> Double {
    let n = l.count
    return abs(signedChord(l, i) - 0.5 * (signedChord(l, (i + n - 1) % n) + signedChord(l, (i + 1) % n)))
}
func distanceToLoop(_ p: Vector2, _ l: [Vector2]) -> Double {
    var best = Double.infinity
    for i in l.indices { best = min(best, PolygonMath.closestPoint(on: l[i], l[(i + 1) % l.count], to: p).distance(to: p)) }
    return best
}
func measureSeam(_ f: OwnedWorldFrame) {
    let bodies = f.metadata.balloons.filter { donutInPress || pressShape != nil || $0.shape != .donut }
    guard bodies.count == 2, bodies[0].layer == bodies[1].layer else { return }
    let ls = bodies.map(loops)
    for k in 0..<2 {
        let own = ls[k][0], peer = ls[1 - k][0]
        for i in own.indices where inside(own[i], peer) || distanceToLoop(own[i], peer) < 0.003 {
            let j = jag(own, i) * 1000
            seamJag.sum += j; seamJag.n += 1; seamJag.max = max(seamJag.max, j)
        }
        for hole in ls[k].dropFirst() { for i in hole.indices {
            let j = jag(hole, i) * 1000
            holeJag.sum += j; holeJag.n += 1; holeJag.max = max(holeJag.max, j)
        } }
    }
}
// BS_PRESSDUMP=<frame0>-<frame1>: per substep and solver stage, how deep the vertices of each
// pressed balloon lie inside the other one's outline (latest positions of each), mm, and how many.
var pressDumpFrame = -1
if let spec = ProcessInfo.processInfo.environment["BS_PRESSDUMP"] {
    let fr = spec.split(separator: "-").compactMap { Int($0) }
    let f0 = fr.first ?? 0, f1 = fr.last ?? Int.max
    var order: [ObjectIdentifier] = []
    var latest: [ObjectIdentifier: [Vector2]] = [:], nexts: [ObjectIdentifier: [Int]] = [:], massOf: [ObjectIdentifier: [Double]] = [:]
    func depth(_ p: Vector2, in q: [Vector2], next: [Int]) -> Double? {
        var odd = false, best = Double.infinity
        for i in q.indices {
            let a = q[i], b = q[next[i]]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) { odd.toggle() }
            let ab = b - a, l2 = ab.lengthSquared
            let t = l2 > 0 ? min(max((p - a).dot(ab) / l2, 0), 1) : 0
            best = min(best, p.distance(to: a + ab * t))
        }
        return odd ? best : nil
    }
    SoftBalloon.diagnosticAnyStageHook = { name, body in
        guard pressDumpFrame >= f0, pressDumpFrame <= f1 else { return }
        let id = ObjectIdentifier(body)
        if !order.contains(id) { order.append(id) }
        latest[id] = body.positions; nexts[id] = body.nextVertex; massOf[id] = body.masses
        guard order.count >= 2, let a = latest[order[0]], let b = latest[order[1]], let na = nexts[order[0]], let nb = nexts[order[1]] else { return }
        var line = String(format: "pressdump f%d %@ body%d", pressDumpFrame, name, order.firstIndex(of: id)!)
        for (k, (p, q, nq)) in [(a, b, nb), (b, a, na)].enumerated() {
            var mx = 0.0, cnt = 0, at = -1
            for i in p.indices { if let d = depth(p[i], in: q, next: nq) { cnt += 1; if d > mx { mx = d; at = i } } }
            let ms = massOf[order[k]] ?? []
            line += String(format: " | %d in %d: %d verts, max %.1f mm @v%d (%.0f mg)", k, 1 - k, cnt, mx * 1000, at, at >= 0 && at < ms.count ? ms[at] * 1e6 : 0)
        }
        print(line)
    }
}
var csv = "frame,t,phase,windowMaxX,overlap_m2,overlap_pt2,layers,centroids\n"
var peak = (area: 0.0, frame: -1), peakLoops = 0.0
var holdLeft = hold, retractLeft = 2.0, settleLeft = 1.0
var phase = "approach"
var n = 0
var lastCentroids: [Vector2] = []
var maxJump = 0.0
var bigJumps = 0
var lastJump: Double? = nil
var stepTotalMS = 0.0, stepMaxMS = 0.0, cpuTotalMS = 0.0, cpuMaxMS = 0.0
let started = Date()
while true {
    let prev = BoardRect(x: windowX, y: -0.5, width: windowWidth, height: display.height + 1)
    var vx = 0.0
    switch phase {
    case "approach":
        vx = speed; windowX = min(windowX + speed * dt, targetMaxX - windowWidth)
        if windowX + windowWidth >= targetMaxX - 1e-12 { phase = "hold" }
    case "hold":
        holdLeft -= dt; if holdLeft <= 0 { phase = "retract" }
    case "retract":
        vx = -speed; windowX -= speed * dt; retractLeft -= dt; if retractLeft <= 0 { phase = "settle" }
    default:
        settleLeft -= dt
    }
    if phase == "settle" && settleLeft <= 0 { break }
    let win = BoardRect(x: windowX, y: -0.5, width: windowWidth, height: display.height + 1)
    let obstacle = WindowObstacle(id: 1, frame: win, previousFrame: prev, velocity: Vector2(x: vx, y: 0), layer: .normal, cornerRadius: 10 / pointsPerMeter)
    t += dt
    pressDumpFrame = n + 1; rowStatFrame = n
    let stepStarted = DispatchTime.now().uptimeNanoseconds, cpuStarted = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, [obstacle]), commands: [], substepsPerFrame: substeps)
    let stepMS = Double(DispatchTime.now().uptimeNanoseconds - stepStarted) / 1e6
    let cpuMS = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStarted) / 1e6
    stepTotalMS += stepMS; stepMaxMS = max(stepMaxMS, stepMS)
    cpuTotalMS += cpuMS; cpuMaxMS = max(cpuMaxMS, cpuMS)
    n += 1
    let o = outlines(frame)
    let sameLayer = o.count == 2 && o[0].layer == o[1].layer
    let area = o.count == 2 && sameLayer ? overlap(o[0].outline, o[1].outline) : 0
    // The same overlap on the snapshot's outer loops (what is drawn): the published boundary
    // concatenates a Donut's hole loop after its outer loop, so the two can differ.
    if area > 0 {
        let pb = frame.metadata.balloons.filter { donutInPress || pressShape != nil || $0.shape != .donut }
        if pb.count == 2 { peakLoops = max(peakLoops, overlap(loops(pb[0])[0], loops(pb[1])[0])) }
    }
    let centroids = frame.metadata.balloons.filter { donutInPress || $0.shape != .donut }.map { Vector2(x: Double($0.centroid.x), y: Double($0.centroid.y)) }
    if lastCentroids.count == centroids.count {
        let jump = zip(lastCentroids, centroids).map { ($0 - $1).length }.max() ?? 0
        lastJump = jump
        maxJump = max(maxJump, jump)
        if jump * pointsPerMeter > 10 { bigJumps += 1 }
    }
    lastCentroids = centroids
    // BS_DEEPSTAT=1: per frame, the pressed pair's vertex-mean and area-centroid distances and
    // the deep-pair threshold 0.85 x (equal-area radii by net outline area).
    if ProcessInfo.processInfo.environment["BS_DEEPSTAT"] != nil {
        let pb = frame.metadata.balloons.filter { donutInPress || pressShape != nil || $0.shape != .donut }
        if pb.count == 2 {
            func netArea(_ b: BalloonSnapshot) -> Double {
                let ls = loops(b); var a = 0.0
                for (k, l) in ls.enumerated() { var s = 0.0
                    for i in l.indices { let p = l[i], q = l[(i + 1) % l.count]; s += p.x * q.y - q.x * p.y }
                    a += (k == 0 ? 1 : -1) * abs(s) / 2 }
                return a
            }
            func v(_ p: SIMD2<Float>) -> Vector2 { Vector2(x: Double(p.x), y: Double(p.y)) }
            let thr = 0.85 * pb.map { (netArea($0) / Double.pi).squareRoot() }.reduce(0, +)
            print(String(format: "deepstat f%d %@ vm %.3f ac %.3f thr %.3f ov %.0f", n, phase, v(pb[0].centroid).distance(to: v(pb[1].centroid)),
                v(pb[0].areaCentroid).distance(to: v(pb[1].areaCentroid)), thr, area * pointsPerMeter * pointsPerMeter))
        }
    }
    if phase == "hold" { measureSeam(frame) }
    if outlineDump != nil {
        for (k, b) in frame.metadata.balloons.enumerated() { for (li, l) in loops(b).enumerated() {
            outlineText += "\(n),\(k),\(li)," + l.map { String(format: "%.6f %.6f", $0.x, $0.y) }.joined(separator: ";") + "\n" } }
    }
    renderVideoFrame(frame, window: win, time: t, overlapPt2: area * pointsPerMeter * pointsPerMeter,
        jumpPt: (lastJump ?? 0) * pointsPerMeter)
    if area > peak.area { peak = (area, n); renderPNG(frame, window: win, name: "peak.png") }
    if phase == "hold" && holdLeft < dt { renderPNG(frame, window: win, name: "hold-end.png") }
    csv += "\(n),\(String(format: "%.4f", t)),\(phase),\(String(format: "%.4f", windowX + windowWidth)),\(area),\(area * pointsPerMeter * pointsPerMeter),\(o.map { $0.layer.rawValue }.joined(separator: "/")),\(centroids.map { String(format: "%.4f:%.4f", $0.x, $0.y) }.joined(separator: " "))\n"
}
renderPNG(frame, window: nil, name: "final.png")
print("frames with a centroid jump > 10 pt: \(bigJumps)")
print(String(format: "seam jag (hold) mean %.3f mm, max %.2f mm over %d contact-vertex samples; hole jag mean %.3f mm, max %.2f mm",
    seamJag.sum / Double(max(seamJag.n, 1)), seamJag.max, seamJag.n, holeJag.sum / Double(max(holeJag.n, 1)), holeJag.max))
if let path = outlineDump { try outlineText.write(toFile: path, atomically: true, encoding: .utf8) }
try csv.write(to: out.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
let finalLayers = outlines(frame).map { $0.layer.rawValue }
print(String(format: "peak overlap of the snapshot outer loops %.0f pt2", peakLoops * pointsPerMeter * pointsPerMeter))
print(String(format: "frames %d in %.1f s; peak same-layer overlap %.6f m2 = %.0f pt2 at frame %d; max per-frame centroid jump %.4f m (%.1f pt); final layers %@",
    n, Date().timeIntervalSince(started), peak.area, peak.area * pointsPerMeter * pointsPerMeter, peak.frame, maxJump, maxJump * pointsPerMeter, finalLayers.joined(separator: "/")))
// Thread CPU time is the steadier number on a loaded machine.
print(String(format: "physics step wall %.2f ms/frame mean, %.2f max; thread CPU %.2f ms/frame mean, %.2f max (%d balloons)",
    stepTotalMS / Double(max(n, 1)), stepMaxMS, cpuTotalMS / Double(max(n, 1)), cpuMaxMS, frame.metadata.balloons.count))

// FEEL video frame (shared with probe122): region x 1.2..2.6 m, y 0..1.85 m, filled loops
// (even-odd), floor line, drag cursor, header with label, time, phase and h/w.
func renderFeelFrame(dir: URL, index: Int, label: String, time: Double, phase: String, hw: Double,
                     loops: [([SIMD2<Double>], [Int])], cursor: SIMD2<Double>?) {
    let x0 = 1.2, scale = 300.0, w = 420, h = 556, header = 40
    guard let ctx = CGContext(data: nil, width: w, height: h + header, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h + header))
    ctx.setLineJoin(.round)
    func pt(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: (p.x - x0) * scale, y: p.y * scale) }
    ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setStrokeColor(CGColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)); ctx.setLineWidth(1)
    for k in 1..<10 { let y = Double(k) * 0.2 * scale; ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: Double(w), y: y)) }
    ctx.strokePath()
    for (vertices, sizes) in loops {
        ctx.beginPath()
        var k = 0
        for n in sizes {
            for i in 0..<n { let q = pt(vertices[k + i]); if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }
            ctx.closePath(); k += n
        }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.35, blue: 0.95, alpha: 0.45)); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)); ctx.setLineWidth(1.2)
        ctx.drawPath(using: .eoFillStroke)
    }
    if let c = cursor {
        let q = pt(c)
        ctx.setStrokeColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)); ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: q.x - 8, y: q.y)); ctx.addLine(to: CGPoint(x: q.x + 8, y: q.y))
        ctx.move(to: CGPoint(x: q.x, y: q.y - 8)); ctx.addLine(to: CGPoint(x: q.x, y: q.y + 8)); ctx.strokePath()
    }
    ctx.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: 3))
    ctx.restoreGState()
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: h, width: w, height: header))
    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double) {
        let font = CTFontCreateWithName("PingFang SC" as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)])
        ctx.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
    }
    text(label, 8, Double(h) + 13, 16)
    text(String(format: "%@  t=%.2f s  h/w %.2f", phase, time, hw), Double(w) - 190, Double(h) + 13, 12)
    guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(String(format: "%04d.png", index)) as CFURL,
        UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}

// FEEL: shared analysis, given per-frame samples (t, centroid, outline) and the drag cursor.
struct FeelSample { let t: Double; let c: SIMD2<Double>; let h: Double; let w: Double; let ymin: Double }
func feelReport(_ name: String, drop: [FeelSample], drag: [FeelSample], cursor: [Double], moveEnd: Int, release: Int) {
    let ys = drop.map { $0.c.y }
    let rest = ys.suffix(30).reduce(0, +) / 30
    print(name, "y every 0.25 s:", stride(from: 0, to: ys.count, by: 15).map { String(format: "%.2f", ys[$0]) }.joined(separator: " "))
    print(name, "w every 0.5 s:", stride(from: 0, to: drop.count, by: 30).map { String(format: "%.3f", drop[$0].w) }.joined(separator: " "))
    let contact = ys.firstIndex { $0 < rest + 0.02 } ?? 0
    var minima: [Int] = [contact], maxima: [Int] = []
    for i in max(contact, 1)..<(ys.count - 1) where ys[i] > ys[i - 1] && ys[i] >= ys[i + 1] { maxima.append(i) }
    let bounces = maxima.map { ys[$0] - rest }.filter { $0 > 0.002 }
    var settle = drop.count
    for i in stride(from: drop.count - 1, through: 0, by: -1) { if abs(ys[i] - rest) > 0.002 { settle = i + 1; break } }
    let squash = drop.map { $0.h / max($0.w, 1e-9) }.min() ?? 0
    let lags = (0..<moveEnd).map { cursor[$0] - drag[$0].c.x }
    let stopX = cursor[moveEnd - 1]
    let overshoot = (moveEnd..<release).map { drag[$0].c.x - stopX }.max() ?? 0
    let holdRest = drag[release - 1].c.x
    var dragSettle = release
    for i in stride(from: release - 1, through: moveEnd, by: -1) { if abs(drag[i].c.x - holdRest) > 0.002 { dragSettle = i + 1; break } }
    print(String(format: "%@ drop: first floor contact %.2f s, rebound heights %@ mm, settle %.2f s, min h/w %.3f | drag: lag mean %.1f max %.1f mm, overshoot %.1f mm, settle after stop %.2f s, swing after release %.1f mm",
        name, minima.first.map { drop[$0].t } ?? -1, bounces.prefix(4).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ","),
        drop[min(settle, drop.count - 1)].t, squash,
        lags.reduce(0, +) / Double(max(lags.count, 1)) * 1000, (lags.max() ?? 0) * 1000, overshoot * 1000,
        drag[min(dragSettle, drag.count - 1)].t - drag[moveEnd].t,
        ((release..<drag.count).map { abs(drag[$0].c.x - holdRest) }.max() ?? 0) * 1000))
    if SoftBalloon.membraneBendLimit > 0 {
        let top = SoftBalloon.diagnosticBendLimitVertices.sorted { $0.value.count > $1.value.count }.prefix(16)
        print("\(name) bend limit moved \(SoftBalloon.diagnosticBendLimitMoves) vertex steps, \(SoftBalloon.diagnosticBendLimitUndone) calls undone; over cap by vertex "
            + top.map { String(format: "v%d:%d(%.0f/%.0f%@)", $0.key, $0.value.count, $0.value.turn, $0.value.goal, $0.value.pressed ? "p" : "") }.joined(separator: " "))
    }
    if SoftBalloon.freeWallGapFloor > 0 {
        let top = SoftBalloon.diagnosticFreeWallGapVertices.sorted { $0.value > $1.value }.prefix(12)
        print(String(format: "%@ free wall gap: %d corrections, largest %.3f mm; by vertex ", name, SoftBalloon.diagnosticFreeWallGapCount, SoftBalloon.diagnosticFreeWallGapMax * 1000)
            + top.map { "v\($0.key):\($0.value)" }.joined(separator: " "))
    }
    // Like-for-like landing: the values above are relative to the final rest, which is
    // lying on its side once the balloon tips over (min h/w then reads the tip, not the
    // impact). Floor contact = outline within 1 mm of the floor; hops = floor clearance.
    let live = Array(drop.dropFirst(3))
    guard let first = live.firstIndex(where: { $0.ymin < 0.001 }), first >= 6 else { return }
    var end = first; while end < live.count && live[end].ymin < 0.001 { end += 1 }
    var hops: [Double] = [], k = end
    while k < live.count {
        var j = k; while j < live.count && live[j].ymin >= 0.001 { j += 1 }
        if j > k { hops.append(live[k..<j].map(\.ymin).max()!) }
        while j < live.count && live[j].ymin < 0.001 { j += 1 }
        k = j
    }
    let free = live[first - 6], dtf = live[1].t - live[0].t
    let tip = live.firstIndex(where: { $0.h < $0.w }).map { String(format: "%.2f s after first contact", live[$0].t - live[first].t) } ?? "no"
    print(String(format: "%@ landing: impact %.2f m/s, first contact %.3f s, height compression %.1f mm (h %.3f -> %.3f), width change %+.1f mm, floor-clearance hops %@ mm, lies on its side: %@",
        name, (live[first - 2].c.y - live[first - 1].c.y) / dtf, Double(end - first) * dtf,
        (free.h - live[first...min(end, live.count - 1)].map(\.h).min()!) * 1000, free.h, live[first...min(end, live.count - 1)].map(\.h).min()!,
        (live[first...min(end, live.count - 1)].map(\.w).max()! - free.w) * 1000,
        hops.prefix(4).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ","), tip))
}

func areaCentroid(_ o: [SIMD2<Double>]) -> SIMD2<Double> {
    var a = 0.0, c = SIMD2<Double>(0, 0)
    for i in o.indices { let p = o[i], q = o[(i + 1) % o.count], k = p.x * q.y - q.x * p.y; a += k; c += (p + q) * k }
    return abs(a) > 1e-12 ? c / (3 * a) : o.reduce(SIMD2<Double>(0, 0), +) / Double(max(o.count, 1))
}
/// Drag metrics for a chosen reference point (e.g. the area centroid), plus lift-off and tilt.
func feelDragLine(_ name: String, drag: [FeelSample], cursor: [Double], moveEnd: Int, release: Int) {
    let lags = (0..<moveEnd).map { cursor[$0] - drag[$0].c.x }
    let stopX = cursor[moveEnd - 1]
    let overshoot = (moveEnd..<release).map { drag[$0].c.x - stopX }.max() ?? 0
    let holdRest = drag[release - 1].c.x
    var dragSettle = release
    for i in stride(from: release - 1, through: moveEnd, by: -1) { if abs(drag[i].c.x - holdRest) > 0.002 { dragSettle = i + 1; break } }
    let lift = drag[0..<release].map(\.ymin).max() ?? 0
    print(String(format: "%@ drag: lag mean %.1f max %.1f mm, lag at stop %.1f mm, overshoot %.1f mm, settle after stop %.2f s, swing after release %.1f mm, max floor clearance while held %.1f mm, min h/w while moving %.3f",
        name, lags.reduce(0, +) / Double(max(lags.count, 1)) * 1000, (lags.max() ?? 0) * 1000, lags.last! * 1000, overshoot * 1000,
        drag[min(dragSettle, drag.count - 1)].t - drag[moveEnd].t,
        ((release..<drag.count).map { abs(drag[$0].c.x - holdRest) }.max() ?? 0) * 1000, lift * 1000,
        drag[0..<moveEnd].map { $0.h / $0.w }.min() ?? 0))
}
