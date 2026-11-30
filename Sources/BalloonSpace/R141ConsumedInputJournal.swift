#if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
import Foundation
@testable import BalloonCore

/// Project-only numerical journal. All calls stay on the Runtime's existing
/// serial World queue (initial setup precedes startup); no observer mutates World.
final class R141ConsumedInputJournal {
    struct Failure: Error, CustomStringConvertible { let description:String; init(_ s:String){description=s} }
    struct Initial: Codable {
        let schema:String, worldState:Data, settings:PhysicsSettings
        let ordinaryResources:[String:String], donutResources:[String:String]
        let obstacles:OwnedGrabInputTraceRecord.Obstacles, metersPerPixel:Double, frameDigest:String
        let cachePolicy:String
    }
    private struct Unsupported: Encodable { let schema:String, reason:String }
    let directory:URL
    private var file:FileHandle?, streamURL:URL?, streamOrdinal=0
    private var records=0, lastSequence:Int?, lastFrame:UInt64?
    private var reasons=Set<String>(), firstIOError:String?, expectedDigest:String?
    private var restoreConfirmed=false, worldFailed=false
    private var expectedSettings:PhysicsSettings?, expectedSpring:OwnedGrabInputTraceRecord.Spring?
    private var streams:[String]=[]
    private var refusalRecoveries:[[String:Any]]=[]   // Workflow 5, bounded

    static func investigationRoot(containing output:URL)throws->URL {
        var candidate=output.standardizedFileURL
        while candidate.path != "/" {
            if candidate.lastPathComponent=="investigations" {return candidate}
            candidate.deleteLastPathComponent()
        }
        throw Failure("Journal output is not below project data/investigations")
    }
    init(directory requested:URL,allowedRoot:URL)throws {
        guard requested.path.hasPrefix("/") else {throw Failure("Journal directory must be absolute")}
        let root=allowedRoot.standardizedFileURL.resolvingSymlinksInPath()
        let location = requested.standardizedFileURL
        // Normalize the existing parent before adding the new directory name.
        let selected = location.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(location.lastPathComponent, isDirectory: true).resolvingSymlinksInPath()
        guard selected.path.hasPrefix(root.path+"/") else {throw Failure("Journal directory must remain below the project investigation root")}
        try FileManager.default.createDirectory(at:selected,withIntermediateDirectories:true)
        directory=selected.appendingPathComponent("run-"+UUID().uuidString,isDirectory:true)
        guard !FileManager.default.fileExists(atPath:directory.path) else {throw Failure("Journal run directory exists")}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
    }
    deinit {try? file?.close()}
    private func encode<T:Encodable>(_ value:T)throws->Data {
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        var data=try encoder.encode(value);data.append(10);return data
    }
    private func begin<T:Encodable>(_ header:T,reason:String?,digest:String?)throws {
        if file != nil {flush(reason:"world-replaced");try file?.close()}
        streamOrdinal += 1;records=0;lastSequence=nil;lastFrame=nil;firstIOError=nil
        reasons=Set(reason.map{[$0]} ?? []);expectedDigest=digest;restoreConfirmed=false;worldFailed=false
        let path=directory.appendingPathComponent(String(format:"world-%04d.ndjson",streamOrdinal))
        try Data().write(to:path,options:.withoutOverwriting)
        file=try FileHandle(forWritingTo:path);streamURL=path;streams.append(path.lastPathComponent)
        try file?.write(contentsOf:encode(header));writeStatus(reason:"opened")
    }
    func bindFreshRestore(to world:PhysicsWorld,state:Data,settings:PhysicsSettings,
        ordinaryResources:[String:String],donutResources:[String:String],obstacles:ObstacleSnapshot,
        metersPerPixel:Double,frameDigest:String)throws {
        let header=Initial(schema:"balloonspace-fresh-grab-consumed/1",worldState:state,settings:settings,
            ordinaryResources:ordinaryResources,donutResources:donutResources,
            obstacles:.init(obstacles),metersPerPixel:metersPerPixel,frameDigest:frameDigest,
            cachePolicy:"fresh World constructor Contact defaults; restore ends pointer lifetimes; no arbitrary mid-grab cache restoration")
        try begin(header,reason:nil,digest:frameDigest)
        expectedSettings=settings;expectedSpring=nil
        world.diagnosticConsumedInputObserver={ [weak self] in self?.append($0) }
    }
    func bindUnreplayable(to world:PhysicsWorld,reason:String)throws {
        expectedSettings=nil;expectedSpring=nil
        try begin(Unsupported(schema:"balloonspace-grab-unreplayable-start/1",reason:reason),reason:reason,digest:nil)
        world.diagnosticConsumedInputObserver={ [weak self] in self?.append($0) }
    }
    func confirmRestoreDigest(_ actual:String) {
        restoreConfirmed=expectedDigest==actual
        if !restoreConfirmed {reasons.insert("restored-frame-digest-differs-or-no-supported-header")}
        writeStatus(reason:"restore-checked")
    }
    private func append(_ record:OwnedGrabInputTraceRecord) {
        var statusChanged=false
        if record.event == .freshRestore {expectedSpring=record.spring}
        if record.event == .stepBegin {
            if let expectedSettings,record.settings != expectedSettings {statusChanged = reasons.insert("settings-change-outside-validated-replay-scope").inserted || statusChanged}
            if let expectedSpring,record.spring != expectedSpring {statusChanged = reasons.insert("spring-or-pixel-mode-change-outside-validated-replay-scope").inserted || statusChanged}
            if record.requestedSubsteps != 1 && record.requestedSubsteps != 4 {
                statusChanged = reasons.insert("substep-policy-outside-validated-one-or-four-substep-scope").inserted || statusChanged
            }
        }
        if record.obstacles?.lifecycle.isEmpty == false {statusChanged = reasons.insert("uncovered-obstacle-lifecycle").inserted || statusChanged}
        if record.commandCovered==false {statusChanged = reasons.insert("uncovered-command-payload").inserted || statusChanged}
        if !record.interaction.covered {statusChanged = reasons.insert("uncovered-active-interaction").inserted || statusChanged}
        if let previous=lastSequence,record.sequence != previous+1 {statusChanged = reasons.insert("record-sequence-gap").inserted || statusChanged}
        if record.event == .stepFailed {worldFailed=true;reasons.insert("failed-step-replay-not-certified-by-current-complete-fixture-reader");statusChanged=true}
        do {
            guard let file else {throw Failure("Journal stream is not open")}
            try file.write(contentsOf:encode(record));records += 1
            lastSequence=record.sequence;lastFrame=record.attemptedFrame
        } catch {if firstIOError==nil {firstIOError=String(describing:error)};statusChanged=true}
        if statusChanged {writeStatus(reason:record.event.rawValue)}
        if record.event == .stepFailed {flush(reason:"World-step-failed")}
    }
    // BEGIN refusal recovery (Workflow 5)
    /// A recovered refusal rolled the world back and forced a retreat without a command. The numerical replay
    /// cannot reproduce that, so the stream is marked unreplayable and the event is listed in the status.
    func noteRefusalRecovery(frame:UInt64,tick:Int,bodyID:Int?,forced:[String]) {
        reasons.insert("refusal-recovery-forced-retreat-not-replayable")
        if refusalRecoveries.count < 32 {
            refusalRecoveries.append(["frame":String(frame),"tick":tick,"bodyID":bodyID as Any? ?? NSNull(),"forced":forced])
        }
        writeStatus(reason:"refusal-recovery")
    }
    // END refusal recovery
    var status:[String:Any] {
        ["schema":"r141-consumed-input-journal-status/1","directory":directory.path,
         "stream":streamURL?.lastPathComponent as Any? ?? NSNull(),"streams":streams,
         "recordsWritten":records,"lastSequence":lastSequence as Any? ?? NSNull(),
         "lastAttemptedFrame":lastFrame as Any? ?? NSNull(),"restoreDigestConfirmed":restoreConfirmed,
         "unreplayableReasons":reasons.sorted(),"ioError":firstIOError as Any? ?? NSNull(),
         "refusalRecoveries":refusalRecoveries,
         "worldStepFailed":worldFailed,"replayValidation":"NOT_RUN_FOR_THIS_STREAM",
         "coverage":"fresh-v3-restore + resume + grabBegin/grabMove/grabEnd; one or four requested substeps; incomplete or unknown records require rejection",
         "AppUIValidation":"NOT_ESTABLISHED_BY_THIS_JOURNAL"]
    }
    private func writeStatus(reason:String) {
        do {
            var value=status;value["flushReason"]=reason
            let data=try JSONSerialization.data(withJSONObject:value,options:[.sortedKeys,.prettyPrinted])
            try data.write(to:directory.appendingPathComponent("status.json"),options:.atomic)
            if let streamURL {try data.write(to:streamURL.appendingPathExtension("status.json"),options:.atomic)}
        } catch {if firstIOError==nil {firstIOError=String(describing:error)}}
    }
    func flush(reason:String) {
        if reason == "Runtime-failure" {reasons.insert("Runtime-failure-or-pre-admission-input-not-covered")}
        do {try file?.synchronize()} catch {if firstIOError==nil {firstIOError=String(describing:error)}}
        writeStatus(reason:reason)
    }
}
#endif
