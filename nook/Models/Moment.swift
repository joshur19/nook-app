import Foundation
import SwiftData

@Model
final class Moment {
    var date: Date
    var content: String
    var followUpTopic: String?
    var followUpDate: Date?

    @Relationship(inverse: \Connection.moments)
    var connection: Connection?

    init(
        date: Date = .now,
        content: String,
        followUpTopic: String? = nil,
        followUpDate: Date? = nil,
        connection: Connection? = nil
    ) {
        self.date = date
        self.content = content
        self.followUpTopic = followUpTopic
        self.followUpDate = followUpDate
        self.connection = connection
    }
}

