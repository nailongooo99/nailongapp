import Foundation
import ActivityKit

@available(iOS 16.1, *)
struct CourseActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
    }
    var occurrenceID: String
    var title: String
    var location: String
    var mode: String? = nil
}
