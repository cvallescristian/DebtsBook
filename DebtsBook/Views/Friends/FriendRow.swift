import SwiftUI
import UIKit

struct FriendRow: View {

    let friend: Friend
    let balance: Decimal

    var body: some View {
        HStack(spacing: 12) {
            FriendAvatar(name: friend.name, photoData: friend.photoData, iconName: friend.iconName)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(friend.name)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    SyncIcon(item: friend)
                        .font(.caption)
                }

                if friend.linkedUserID != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "link.circle.fill")
                        Text("Connected")
                    }
                    .font(.caption)
                    .foregroundStyle(.tint)
                } else if friend.connectionID != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "hourglass")
                        Text("Invite Pending")
                    }
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                AmountText(amount: balance, tone: AmountText.Tone(balance: balance), showsSign: balance != 0)
                    .lineLimit(1)
                Text(balanceCaption)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.dbMuted)
                    .lineLimit(1)
            }
            .layoutPriority(1)
        }
    }
}

private extension FriendRow {
    var balanceCaption: String {
        if balance > 0 {
            return "You're owed"
        }
        if balance < 0 {
            return "You owe"
        }
        return "All square"
    }
}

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
        RoundedRectangle(cornerRadius: size * DBMetrics.avatarRadius / 36, style: .continuous)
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

#Preview {
    List {
        FriendRow(friend: Friend(name: "Testing Friend"), balance: 42.50)
        FriendRow(friend: Friend(name: "valles.cristian1992@gmail.com"), balance: 0)
        FriendRow(friend: Friend(name: "Jane Doe"), balance: -18)
    }
}
