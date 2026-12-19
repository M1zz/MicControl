// MicControlApp.swift — MicDial
// Menu bar app: hardware gain, mute, direct monitoring and headphone volume for USB mics.

import SwiftUI

@main
struct MicControlApp: App {
    @StateObject private var model = AudioModel()
    @StateObject private var meter = LevelMeter()

    var body: some Scene {
        MenuBarExtra {
            ContentView(meter: meter).environmentObject(model)
                .task { await TipJar.shared.start() }
        } label: {
            Image(nsImage: model.micMuted == true ? MenuBarIcon.muted : MenuBarIcon.normal)
        }
        .menuBarExtraStyle(.window)
    }
}
