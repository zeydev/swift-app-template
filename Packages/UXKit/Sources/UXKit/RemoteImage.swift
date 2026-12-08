import DesignKit
import SwiftUI
import UIKit

private final class RemoteImageCache: @unchecked Sendable {
    private let cache = NSCache<NSURL, UIImage>()

    func image(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func insert(_ image: UIImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }
}

/// A remote image with an in-memory cache, sized by the caller.
///
/// This is the template-sized stand-in for Kingfisher: enough for avatars and
/// generated images, no dependency, no disk cache. Add a disk layer only when an
/// app needs images to survive a relaunch.
public struct RemoteImage: View {
    public enum Placeholder {
        case empty
        case symbol(String)
    }

    private static let cache = RemoteImageCache()

    private let url: URL?
    private let contentMode: ContentMode
    private let placeholder: Placeholder

    @Environment(\.theme) private var theme
    @State private var phase: Phase = .idle

    private enum Phase {
        case idle, loading, loaded(UIImage), failed
    }

    public init(url: URL?, contentMode: ContentMode = .fill, placeholder: Placeholder = .empty) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    public var body: some View {
        Group {
            switch phase {
            case .loaded(let image):
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            case .idle, .loading:
                placeholderView
                    .overlay { ProgressView().tint(theme.textMuted) }
            case .failed:
                placeholderView
                    .overlay {
                        Image(systemName: "photo")
                            .font(.title3)
                            .foregroundStyle(theme.textMuted)
                    }
            }
        }
        .clipped()
        .task(id: url) { await load() }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var placeholderView: some View {
        switch placeholder {
        case .empty:
            theme.surface
        case .symbol(let name):
            theme.surface.overlay {
                Image(systemName: name)
                    .font(.title3)
                    .foregroundStyle(theme.textMuted)
            }
        }
    }

    @MainActor
    private func load() async {
        guard let url else {
            phase = .failed
            return
        }
        if let cached = Self.cache.image(for: url) {
            phase = .loaded(cached)
            return
        }

        phase = .loading
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                phase = .failed
                return
            }
            guard let image = UIImage(data: data) else {
                phase = .failed
                return
            }
            Self.cache.insert(image, for: url)
            guard !Task.isCancelled else { return }
            phase = .loaded(image)
        } catch is CancellationError {
            // A new URL replaced this one; leave the placeholder until it loads.
        } catch {
            phase = .failed
        }
    }
}
