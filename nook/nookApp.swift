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
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
        }
        .modelContainer(for: [Connection.self, Moment.self])
    }
}
