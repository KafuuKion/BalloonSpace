import Foundation
public struct ContactLifecycleFailure: Error, CustomStringConvertible {
    public let reason: String
    public let ownerWitness: [String:Any]?
    public init(reason: String, ownerWitness: [String:Any]? = nil) {
        self.reason = reason; self.ownerWitness = ownerWitness
    }
    public var description: String { reason }
}
