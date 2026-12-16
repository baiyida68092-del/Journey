import SwiftUI

@main
struct MyApp: App {
    @State private var library = JourneyLibrary()
    @State private var memory = MemoryCenter()
    @State private var systemPhotos = SystemPhotoLibrary()

    var body: some Scene {
        WindowGroup("Journey") {
            ContentView()
                .environment(library)
                .environment(memory)
                .environment(systemPhotos)
                #if !os(macOS)
                .preferredColorScheme(.dark)
                #endif
                .tint(Darkroom.controlTint)
                .scrollIndicators(.never)
        }
        .commands { LibraryCommands() }
        #if os(macOS)
        .defaultSize(width: 1280, height: 840)
        .windowToolbarStyle(.unified)
        #endif
    }
}
