import SwiftUI

private struct InputFieldStyle: ViewModifier {
    /// Off for screens whose own padding already lines the field up with the buttons.
    let inset: Bool

    func body(content: Content) -> some View {
        content
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(Color.dbSurface)
            .clipShape(RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DBMetrics.fieldRadius, style: .continuous)
                    .strokeBorder(Color.dbSeparator, lineWidth: 1)
            )
            .padding(.horizontal, inset ? 16 : 0)
    }
}

extension View {
    func authFieldStyle(inset: Bool = true) -> some View {
        modifier(InputFieldStyle(inset: inset))
    }
}
