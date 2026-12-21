import SwiftUI

@main
struct PhotoSwipeApp: App {
    @StateObject private var libraryService = PhotoLibraryService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(libraryService)
                .preferredColorScheme(.dark)
        }
    }
}
