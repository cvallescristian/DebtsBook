import SwiftUI
import UIKit

struct FriendAvatar: View {
    let name: String
    var photoData: Data? = nil
    var iconName: String? = nil
    var size: CGFloat = 36

    private var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    /// Rounded square, scaled from the 36pt design size.
    private var shape: RoundedRectangle {
        .dbTile(size: size)
    }

    var body: some View {
        Group {
            if let photoData, let uiImage = UIImage(data: photoData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else if let iconName {
                shape
                    .fill(Color.dbBrandTint)
                    .overlay {
                        Image(systemName: iconName)
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
            } else {
                shape
                    .fill(Color.dbBrandTint)
                    .overlay {
                        Text(initials)
                            .font(.system(size: size * 0.4, weight: .bold))
                            .foregroundStyle(.tint)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}
