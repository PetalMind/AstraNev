#if os(iOS)
import Foundation
import Testing
@testable import NaviAstra

struct VoiceGuidanceQueueCriticalTests {
    @Test func navigationInstructionsCannotSurviveALongAudioWait() {
        #expect(VoicePendingGuidancePolicy.isFresh(updatedUptime: 100, now: 103, urgent: false))
        #expect(!VoicePendingGuidancePolicy.isFresh(updatedUptime: 100, now: 115, urgent: false))
        #expect(!VoicePendingGuidancePolicy.isFresh(updatedUptime: 100, now: 103, urgent: true))
        // Only a new progress observation may make a pending instruction fresh again.
        #expect(VoicePendingGuidancePolicy.isFresh(updatedUptime: 114, now: 115, urgent: false))
        #expect(!VoicePendingGuidancePolicy.isFresh(updatedUptime: 116, now: 115, urgent: false))
    }

    @Test func advancingManeuverInvalidatesHeldDirectionsButNotUnrelatedAlerts() {
        let identity = "turnRight|Dluga|520000-210000"
        #expect(!VoicePendingGuidancePolicy.isObsoleteManeuver(
            key: "maneuver|\(identity)|stage-0", currentIdentity: identity))
        #expect(VoicePendingGuidancePolicy.isObsoleteManeuver(
            key: "maneuver|turnLeft|Krotka|520010-210020|stage-1", currentIdentity: identity))
        #expect(VoicePendingGuidancePolicy.isObsoleteManeuver(
            key: "roundabout-enter|roundaboutEnter|Rondo|520020-210010", currentIdentity: identity))
        #expect(!VoicePendingGuidancePolicy.isObsoleteManeuver(
            key: "road-event|accident|520010-210020|stage-1", currentIdentity: identity))
    }

    @Test func closerStageReplacesOldDistanceWithoutSuppressingOtherEvents() {
        #expect(VoicePendingGuidancePolicy.supersedes("maneuver|A|stage-0", with: "maneuver|A|stage-1"))
        #expect(VoicePendingGuidancePolicy.supersedes("road-event|A|stage-1", with: "road-event|A|stage-2"))
        #expect(!VoicePendingGuidancePolicy.supersedes("maneuver|A|stage-1", with: "maneuver|A|stage-0"))
        #expect(!VoicePendingGuidancePolicy.supersedes("maneuver|A|stage-0", with: "maneuver|B|stage-1"))
        #expect(!VoicePendingGuidancePolicy.supersedes("arrival|A", with: "maneuver|A|stage-1"))
    }
}
#endif
