#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import CryptoKit

/// Immutable lossless geometric operation stream bound by the authorized publication.
/// JSON is transport encoding only; exact rational numerators/denominators remain strings.
/// Construction is internal to Core. Decoding arbitrary bytes cannot attach this to a snapshot.
public struct SelectedHoleRenderLineage: Equatable, Sendable {
    public let geometryDigest: String
    public let encodedActions: Data
    public let digest: String
    enum Failure: Error { case input }
    init(geometryDigest: String, encodedActions: Data, projectionWorkReport:((SelectedHoleGeneratedSlotProjection.Work)->Void)?=nil) throws {
        guard !geometryDigest.isEmpty, !encodedActions.isEmpty, encodedActions.count <= 2*1024*1024,
              let value=try JSONSerialization.jsonObject(with:encodedActions) as? [String:Any],
              let schema=value["schema"] as? String,
              ["ordered-geometric-actions/1","ordered-geometric-actions/2","ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(schema),
              let n=value["originalRenderCount"] as? Int,n>0,n<=4096,
              let physical=value["physicalCount"] as? Int,physical>0,physical<=n,
              let actions=value["actions"] as? [[String:Any]],actions.count<=512,
              let initialD=value["initialWorldDoubleBits"] as? [[String]],initialD.count==n,
              let initialF=value["initialWorldFloatBits"] as? [[String]],initialF.count==n,
              let versions=value["initialVersions"] as? [Int],versions==Array(repeating:0,count:n)
        else {throw Failure.input}
        if ["ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(schema) {
            guard value["geometryDigest"] as? String == geometryDigest else {throw Failure.input}
        }
        if schema=="ordered-geometric-actions/4-generated-slot-projection-experiment" {
#if !BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT
            throw Failure.input
#else
            var projectionWork=SelectedHoleGeneratedSlotProjection.Work()
            guard let object=value["outputProjection"] else {throw Failure.input}
            let projection=try JSONDecoder().decode(SelectedHoleGeneratedSlotProjection.self,from:JSONSerialization.data(withJSONObject:object))
            try projection.validateStructure(actionCount:actions.count,work:&projectionWork)
            guard projection.originalCount==n,projection.physicalCount==physical else {throw Failure.input}
            projectionWorkReport?(projectionWork)
#endif
        }
        for row in initialD+initialF {
            guard row.count==2,row.allSatisfy({$0.count==16 && UInt64($0,radix:16) != nil}) else {throw Failure.input}
        }
        self.geometryDigest=geometryDigest;self.encodedActions=encodedActions
        var data=Data("selected-hole-geometric-lineage-transport/2-resource-envelope-r3".utf8)
        data.append(Data(geometryDigest.utf8));data.append(0);data.append(encodedActions)
        digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    }
}
#endif

#else
#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import CryptoKit

/// Immutable lossless geometric operation stream bound by the authorized publication.
/// JSON is transport encoding only; exact rational numerators/denominators remain strings.
/// Construction is internal to Core. Decoding arbitrary bytes cannot attach this to a snapshot.
public struct SelectedHoleRenderLineage: Equatable, Sendable {
    public let geometryDigest: String
    public let encodedActions: Data
    public let digest: String
    enum Failure: Error { case input }
    init(geometryDigest: String, encodedActions: Data) throws {
        guard !geometryDigest.isEmpty, !encodedActions.isEmpty, encodedActions.count <= 512*1024,
              let value=try JSONSerialization.jsonObject(with:encodedActions) as? [String:Any],
              let schema=value["schema"] as? String,
              ["ordered-geometric-actions/1","ordered-geometric-actions/2","ordered-geometric-actions/3"].contains(schema),
              let n=value["originalRenderCount"] as? Int,n>0,n<=4096,
              let physical=value["physicalCount"] as? Int,physical>0,physical<=n,
              let actions=value["actions"] as? [[String:Any]],actions.count<=128,
              let initialD=value["initialWorldDoubleBits"] as? [[String]],initialD.count==n,
              let initialF=value["initialWorldFloatBits"] as? [[String]],initialF.count==n,
              let versions=value["initialVersions"] as? [Int],versions==Array(repeating:0,count:n)
        else {throw Failure.input}
        if schema=="ordered-geometric-actions/3" {
            guard value["geometryDigest"] as? String == geometryDigest else {throw Failure.input}
        }
        for row in initialD+initialF {
            guard row.count==2,row.allSatisfy({$0.count==16 && UInt64($0,radix:16) != nil}) else {throw Failure.input}
        }
        self.geometryDigest=geometryDigest;self.encodedActions=encodedActions
        var data=Data("selected-hole-geometric-lineage-transport/1".utf8)
        data.append(Data(geometryDigest.utf8));data.append(0);data.append(encodedActions)
        digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
    }
}
#endif

#endif
