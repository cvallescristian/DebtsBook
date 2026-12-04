import Foundation
import Observation
import Supabase
import UIKit

private struct MyProfileRow: Decodable {
    let display_name: String?
    let avatar_path: String?
}

private struct ConnectedProfileRow: Decodable {
    let user_id: UUID
    let display_name: String?
    let avatar_path: String?
}

private struct DisplayNameParams: Encodable {
    let p_name: String?
}

private struct AvatarParams: Encodable {
    let p_has_photo: Bool
}

/// Your profile name and photo (migration 0022), and the photos of people you're connected to.
/// Photos live in the private `avatars` bucket at `<user id>/avatar.jpg`.
@MainActor
@Observable
final class ProfileService {
    static let shared = ProfileService()

    private let client = SupabaseManager.shared.client
    private(set) var displayName: String?
    private(set) var photo: Data?
    /// Connected people's photos, by their user ID.
    private(set) var friendPhotos: [UUID: Data] = [:]
    private var loadedPaths: [String: Data] = [:]
    var lastError: String?

    private init() {}

    static func photoPath(for userID: UUID) -> String {
        "\(userID.uuidString.lowercased())/avatar.jpg"
    }

    func refresh() async {
        guard AuthService.shared.syncUserID != nil else {
            displayName = nil
            photo = nil
            friendPhotos = [:]
            loadedPaths = [:]
            return
        }
        if let rows: [MyProfileRow] = try? await client.rpc("my_profile").execute().value, let row = rows.first {
            displayName = row.display_name
            photo = await download(row.avatar_path)
        }
        if let rows: [ConnectedProfileRow] = try? await client.rpc("connected_profiles").execute().value {
            var photos: [UUID: Data] = [:]
            for row in rows {
                if let data = await download(row.avatar_path) {
                    photos[row.user_id] = data
                }
            }
            friendPhotos = photos
        }
    }

    /// Saves your name (blank clears it). Returns false with `lastError` set when it fails.
    func setDisplayName(_ name: String) async -> Bool {
        do {
            let saved: String? = try await client.rpc("set_display_name", params: DisplayNameParams(p_name: name)).execute().value
            displayName = saved
            lastError = nil
            return true
        } catch {
            lastError = "Couldn't save your name. \(error.localizedDescription)"
            return false
        }
    }

    /// Uploads `imageData` as your photo, downsized to a small square-ish JPEG.
    func setPhoto(_ imageData: Data) async -> Bool {
        guard let userID = AuthService.shared.syncUserID, let jpeg = Self.profileJPEG(from: imageData) else { return false }
        let path = Self.photoPath(for: userID)
        do {
            try await client.storage.from("avatars").upload(path, data: jpeg, options: FileOptions(cacheControl: "60", contentType: "image/jpeg", upsert: true))
            try await client.rpc("set_avatar", params: AvatarParams(p_has_photo: true)).execute()
            photo = jpeg
            loadedPaths[path] = jpeg
            lastError = nil
            return true
        } catch {
            lastError = "Couldn't save your photo. \(error.localizedDescription)"
            return false
        }
    }

    func removePhoto() async -> Bool {
        guard let userID = AuthService.shared.syncUserID else { return false }
        let path = Self.photoPath(for: userID)
        do {
            try await client.rpc("set_avatar", params: AvatarParams(p_has_photo: false)).execute()
            _ = try? await client.storage.from("avatars").remove(paths: [path])
            photo = nil
            loadedPaths[path] = nil
            lastError = nil
            return true
        } catch {
            lastError = "Couldn't remove your photo. \(error.localizedDescription)"
            return false
        }
    }

    private func download(_ path: String?) async -> Data? {
        guard let path else { return nil }
        if let cached = loadedPaths[path] { return cached }
        guard let data = try? await client.storage.from("avatars").download(path: path) else { return nil }
        loadedPaths[path] = data
        return data
    }

    /// At most 512 points on the long side, JPEG at 0.8: well under the bucket's 1 MB limit.
    static func profileJPEG(from data: Data, maxDimension: CGFloat = 512) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

extension Friend {
    /// Your own photo or icon for this friend wins; otherwise a connected friend's profile photo.
    @MainActor var displayPhoto: Data? {
        if let photoData { return photoData }
        guard iconName == nil, let linkedUserID else { return nil }
        return ProfileService.shared.friendPhotos[linkedUserID]
    }
}
