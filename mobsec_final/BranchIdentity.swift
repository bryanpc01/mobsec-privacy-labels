import SwiftUI

/// Which git branch this build came from.
/// Edit these two lines on each branch so builds are easy to tell apart.
/// Suggested: main = .gray, honest = .green, missing-reason = .orange, tracking-domain = .red
enum BranchIdentity {
    static let name = "honest"
    static let color: Color = .green
}

/// Draws a colored frame around the whole screen. Taps pass straight through it.
struct BranchBorder: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: 55, style: .continuous)   // close to modern iPhone screen corners
                .strokeBorder(BranchIdentity.color, lineWidth: 6)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    func branchBorder() -> some View { modifier(BranchBorder()) }
}
