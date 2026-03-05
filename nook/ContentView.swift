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
        ZStack {
            Color.nookCream
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                Text("Nook")
                    .font(.nookConnectionTitle())
                    .foregroundStyle(Color.nookForestGreen)

                Text("A mindful place for your relationships.")
                    .font(.body)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(24)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(SampleData.previewContainer())
}
