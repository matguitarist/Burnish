import SwiftUI

/// The one button of a page that does its job, in the accent color. Its text follows what macOS draws under it: the
/// accent while the window is in front, gray when it isn't or when there is nothing to do.
private struct MainAction: ViewModifier {
    let isEnabled: Bool
    @Environment(\.appearsActive) private var isActive

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .foregroundStyle(!isEnabled ? Color.secondary : isActive ? Palette.onAccent : Color.primary)
            .disabled(!isEnabled)
    }
}

extension View {
    func mainAction(isEnabled: Bool) -> some View { modifier(MainAction(isEnabled: isEnabled)) }
}
