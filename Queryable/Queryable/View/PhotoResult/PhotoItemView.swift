//
//  PhotoItemView.swift
//  Queryable
//
//  A thumbnail that fills whatever frame it is given (cropped, not letterboxed).
//

import SwiftUI
import Photos

struct PhotoItemView: View {
    var asset: PhotoAsset
    var cache: CachedImageManager?
    var imageSize: CGSize

    @State private var image: Image?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image {
                    image
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .accessibilityLabel(asset.accessibilityLabel)
            .task(id: asset.id) {
                guard image == nil, let cache else { return }
                await cache.requestImage(for: asset, targetSize: imageSize) { result in
                    guard let uiImage = result?.image else { return }
                    Task { @MainActor in
                        withAnimation(.easeOut(duration: 0.15)) {
                            self.image = Image(uiImage: uiImage)
                        }
                    }
                }
            }
    }
}
