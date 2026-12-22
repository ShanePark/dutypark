import Combine
import SwiftUI
import UIKit

nonisolated enum DPProfileAvatarShape: Sendable {
    case circle
    case roundedRectangle(cornerRadius: CGFloat)
}

nonisolated enum DPProfileAvatarPresentation {
    static let defaultAssetName = "DefaultProfile"

    /// A false `hasProfilePhoto` skips a request that can only end in a 404. A missing
    /// value means an older payload without the field, so the photo is still requested.
    static func profilePhotoURL(
        memberID: MemberID?,
        hasProfilePhoto: Bool?,
        version: Int64
    ) -> URL? {
        guard hasProfilePhoto != false, let memberID else { return nil }
        return AppConfiguration.apiBaseURL
            .appending(path: "members/\(memberID)/profile-photo")
            .appending(queryItems: [
                URLQueryItem(name: "thumbnail", value: "true"),
                URLQueryItem(name: "v", value: String(version)),
            ])
    }
}

/// A lazy container can cancel a request while a card is being materialized, so
/// failures are not remembered and the next appearance requests the URL again.
@MainActor
final class DPProfileImageLoader: ObservableObject {
    typealias DataLoader = @Sendable (URL) async throws -> Data

    @Published private(set) var image: UIImage?

    private static let maximumAttempts = 2
    private static let cache: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()
    private let dataLoader: DataLoader
    private var activeRequestID = UUID()

    init(dataLoader: @escaping DataLoader = DPProfileImageLoader.fetchData) {
        self.dataLoader = dataLoader
    }

    /// Only successful, decodable responses are cached.
    func load(_ url: URL?) async {
        guard !Task.isCancelled else { return }

        let requestID = UUID()
        activeRequestID = requestID

        guard let url else {
            image = nil
            return
        }

        if let cachedData = Self.cache.object(forKey: url as NSURL) as Data?,
           let cachedImage = UIImage(data: cachedData) {
            image = cachedImage
            return
        }

        image = nil

        for attempt in 0..<Self.maximumAttempts {
            guard !Task.isCancelled else { return }

            do {
                let data = try await dataLoader(url)
                try Task.checkCancellation()

                guard activeRequestID == requestID,
                      let loadedImage = UIImage(data: data) else {
                    return
                }

                Self.cache.setObject(
                    data as NSData,
                    forKey: url as NSURL,
                    cost: data.count
                )
                image = loadedImage
                return
            } catch {
                // A cancellation error can arrive while this request is still active; it
                // counts as transient and gets the one retry below.
                guard !Task.isCancelled, activeRequestID == requestID else {
                    return
                }

                if attempt == Self.maximumAttempts - 1 || !Self.shouldRetry(error) {
                    image = nil
                    return
                }
            }
        }
    }

    private static func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .useProtocolCachePolicy

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private static func shouldRetry(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }

        switch error.code {
        case .cancelled,
             .timedOut,
             .cannotFindHost,
             .cannotConnectToHost,
             .networkConnectionLost,
             .dnsLookupFailed,
             .notConnectedToInternet,
             .resourceUnavailable:
            return true
        default:
            return false
        }
    }
}

/// The signed-in account's photo. The login payload carries no photo, so the root view
/// takes it from the account's own profile.
nonisolated struct DPAccountProfilePhoto: Equatable, Sendable {
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
}

extension EnvironmentValues {
    /// `nil` until the account's profile has loaded.
    @Entry var dpAccountProfilePhoto: DPAccountProfilePhoto?
}

/// The fallback image deliberately has no member initial: the name is shown as text
/// next to the avatar.
struct DPProfileAvatar: View {
    let memberID: MemberID?
    let hasProfilePhoto: Bool?
    let profilePhotoVersion: Int64
    let size: CGSize
    var shape: DPProfileAvatarShape = .circle
    @StateObject private var imageLoader: DPProfileImageLoader

    init(
        memberID: MemberID?,
        hasProfilePhoto: Bool?,
        profilePhotoVersion: Int64,
        size: CGFloat,
        shape: DPProfileAvatarShape = .circle
    ) {
        self.memberID = memberID
        self.hasProfilePhoto = hasProfilePhoto
        self.profilePhotoVersion = profilePhotoVersion
        self.size = CGSize(width: size, height: size)
        self.shape = shape
        _imageLoader = StateObject(wrappedValue: DPProfileImageLoader())
    }

    init(
        memberID: MemberID?,
        hasProfilePhoto: Bool?,
        profilePhotoVersion: Int64,
        size: CGSize,
        shape: DPProfileAvatarShape = .circle
    ) {
        self.memberID = memberID
        self.hasProfilePhoto = hasProfilePhoto
        self.profilePhotoVersion = profilePhotoVersion
        self.size = size
        self.shape = shape
        _imageLoader = StateObject(wrappedValue: DPProfileImageLoader())
    }

    var body: some View {
        content
            .task(id: photoURL) {
                await imageLoader.load(photoURL)
            }
    }

    private var photoURL: URL? {
        DPProfileAvatarPresentation.profilePhotoURL(
            memberID: memberID,
            hasProfilePhoto: hasProfilePhoto,
            version: profilePhotoVersion
        )
    }

    @ViewBuilder
    private var content: some View {
        let image: Image = if let loadedImage = imageLoader.image {
            Image(uiImage: loadedImage)
        } else {
            Image(DPProfileAvatarPresentation.defaultAssetName)
        }

        switch shape {
        case .circle:
            image
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .background(DPColor.backgroundTertiary)
                .clipShape(Circle())
        case .roundedRectangle(let cornerRadius):
            image
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .background(DPColor.backgroundTertiary)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}
