//
//  nookApp.swift
//  nook
//
//  Created by Joshua Rück on 05.03.26.
//

import SwiftUI
import SwiftData

@main
struct NookApp: App {
    @State private var circleSettings = CircleSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
                .environment(circleSettings)
        }
        .modelContainer(for: [Connection.self, Moment.self])
    }
}
