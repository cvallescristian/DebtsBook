import SwiftUI

private struct InputFieldStyle: ViewModifier {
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
            .padding(.horizontal)
    }
}

extension View {
    func authFieldStyle() -> some View {
        modifier(InputFieldStyle())
    }
}
