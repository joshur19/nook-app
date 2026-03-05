//
//  ContentView.swift
//  nook
//
//  Created by Joshua Rück on 05.03.26.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    var body: some View {
        HomeView()
    }
}

#Preview {
    ContentView()
        .modelContainer(SampleData.previewContainer())
}
