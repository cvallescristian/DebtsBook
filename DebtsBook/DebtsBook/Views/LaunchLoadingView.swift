import SwiftUI

struct LaunchLoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            IconTile(systemName: "person.crop.circle.badge.checkmark")
            ProgressView()
        }
    }
}

#Preview {
    LaunchLoadingView()
}
