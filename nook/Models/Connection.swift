import Foundation
import SwiftData

@Model
final class Connection {
    var name: String
    var birthday: Date?
    var circle: Circle
    var partnerName: String?
    var favoriteThings: String?
    var howWeMet: String?

    @Relationship(deleteRule: .cascade)
    var moments: [Moment] = []

    init(
        name: String,
        birthday: Date? = nil,
        circle: Circle,
        partnerName: String? = nil,
        favoriteThings: String? = nil,
        howWeMet: String? = nil
    ) {
        self.name = name
        self.birthday = birthday
        self.circle = circle
        self.partnerName = partnerName
        self.favoriteThings = favoriteThings
        self.howWeMet = howWeMet
    }
}

