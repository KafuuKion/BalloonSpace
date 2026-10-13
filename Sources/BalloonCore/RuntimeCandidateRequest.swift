#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
#if BALLOON_DONUT_RUNTIME_CANDIDATE
import Foundation
struct DonutRuntimeCandidateRequest {
 let identifier:String
 let firstAttempt:Int
 let lastAttempt:Int
}
struct DonutRuntimeCandidateOffer {
 let identifier:String
 let refusal:String?
}
#endif

#endif
