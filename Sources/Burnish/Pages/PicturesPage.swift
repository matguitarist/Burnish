import SwiftUI

/// The pictures that are open: a large view, a strip of thumbnails, and an inspector.
struct PicturesPage: View {
    var body: some View {
        ContentUnavailableView("No Pictures", systemImage: "photo.on.rectangle.angled",
                               description: Text("Clean up a picture, or make it larger."))
            .navigationTitle("Pictures")
    }
}
