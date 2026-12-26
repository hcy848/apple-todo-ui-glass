import ActivityKit
import Foundation

struct FocusActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var label: String
        var resting: Bool
        var start: Date?
        var end: Date?
        var frozen: Int
        var waiting: Bool
    }

    var sessionID: UUID
}
