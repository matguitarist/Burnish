import Foundation

/// The sidebar pages. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case pictures, library, activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pictures: String(localized: "Pictures")
        case .library: String(localized: "Library")
        case .activity: String(localized: "Activity")
        }
    }

    var symbol: String {
        switch self {
        case .pictures: "photo.on.rectangle.angled"
        case .library: "square.stack.3d.up"
        case .activity: "list.bullet.rectangle"
        }
    }
}
