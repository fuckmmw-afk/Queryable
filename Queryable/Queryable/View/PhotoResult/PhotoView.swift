//
//  PhotoView.swift
//  Queryable
//
//  Full photo with zoom; glass toolbar with share, favourite, similar photos, info, delete.
//

import SwiftUI
import Photos

struct PhotoView: View {
    let asset: PhotoAsset
    @ObservedObject var photoSearcher: PhotoSearcher

    @AppStorage("HAS_NETWORK_PERMISSION") private var allowICloud = false
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLowerQuality = false
    @State private var isFavorite = false
    @State private var showSimilar = false
    @State private var showInfo = false
    @State private var confirmDelete = false
    @State private var requestID: PHImageRequestID?

    var body: some View {
        ZStack {
            if let image {
                ZoomableScrollView {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(asset.accessibilityLabel)
                }
            } else {
                ProgressView()
            }
            if isLowerQuality && allowICloud {
                VStack {
                    Spacer()
                    Label("Загружаю из iCloud…", systemImage: "icloud.and.arrow.down")
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(dateTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let image {
                ToolbarItem(placement: .bottomBar) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Фото", image: Image(uiImage: image)))
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    isFavorite.toggle()
                    let newValue = isFavorite
                    Task { await asset.setIsFavorite(newValue) }
                } label: {
                    Label("Избранное", systemImage: isFavorite ? "heart.fill" : "heart")
                }
                Button {
                    showSimilar = true
                    Task { await photoSearcher.similarPhoto(with: asset) }
                } label: {
                    Label("Похожие", systemImage: "square.grid.3x3.topleft.filled")
                }
                Button {
                    showInfo = true
                } label: {
                    Label("Информация", systemImage: "info.circle")
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Удалить", systemImage: "trash")
                }
            }
        }
        .confirmationDialog("Удалить фото из галереи?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                Task {
                    await asset.delete()
                    await photoSearcher.deleteEmbeddingByAsset(asset: asset)
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showSimilar) {
            SimilarPhotosSheet(photoSearcher: photoSearcher)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showInfo) {
            PhotoInfoSheet(asset: asset, isInCloudOnly: isLowerQuality, allowICloud: $allowICloud) {
                load()
            }
            .presentationDetents([.medium])
        }
        .task {
            isFavorite = asset.isFavorite
            load()
        }
    }

    private var dateTitle: String {
        guard let date = asset.phAsset?.creationDate else { return "" }
        return date.formatted(.dateTime.day().month(.wide).year())
    }

    private func load() {
        let cache = photoSearcher.photoCollection.cache
        let allow = allowICloud
        Task {
            if let requestID {
                await cache.cancelImageRequest(for: requestID)
            }
            requestID = await cache.requestFullImage(for: asset, allowNetwork: allow) { result in
                Task { @MainActor in
                    guard let result, let image = result.image else { return }
                    self.image = image
                    self.isLowerQuality = result.isLowerQuality
                }
            }
        }
    }
}

struct PhotoInfoSheet: View {
    let asset: PhotoAsset
    let isInCloudOnly: Bool
    @Binding var allowICloud: Bool
    let reload: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let date = asset.phAsset?.creationDate {
                    LabeledContent("Дата", value: date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()))
                }
                if let phAsset = asset.phAsset {
                    LabeledContent("Размер", value: "\(phAsset.pixelWidth) × \(phAsset.pixelHeight)")
                }
                Section {
                    if isInCloudOnly && !allowICloud {
                        Label("Оригинал в iCloud, показана копия низкого качества.", systemImage: "icloud")
                    } else {
                        Label("Фото в полном качестве.", systemImage: "checkmark.circle")
                    }
                    Toggle("Загружать оригиналы из iCloud", isOn: $allowICloud)
                        .onChange(of: allowICloud) { _, newValue in
                            if newValue { reload() }
                        }
                } footer: {
                    Text("Поиск всегда работает без сети. Интернет нужен только чтобы скачать оригинал фото, которое лежит в iCloud.")
                }
            }
            .navigationTitle("Информация")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct SimilarPhotosSheet: View {
    @ObservedObject var photoSearcher: PhotoSearcher
    @Environment(\.displayScale) private var displayScale
    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 180), spacing: 3)]

    var body: some View {
        NavigationStack {
            Group {
                if photoSearcher.isFindingSimilarPhotos {
                    ProgressView("Ищу похожие…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if photoSearcher.similarPhotoAssets.isEmpty {
                    ContentUnavailableView("Нет похожих", systemImage: "photo.on.rectangle", description: Text("Этого фото ещё нет в индексе."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 3) {
                            ForEach(photoSearcher.similarPhotoAssets.dropFirst()) { asset in
                                NavigationLink(value: asset) {
                                    Color.clear
                                        .aspectRatio(1, contentMode: .fit)
                                        .overlay {
                                            PhotoItemView(asset: asset, cache: photoSearcher.photoCollection.cache, imageSize: thumbSize)
                                        }
                                        .clipShape(.rect(cornerRadius: 6))
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                    }
                }
            }
            .navigationTitle("Похожие фото")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PhotoAsset.self) { asset in
                PhotoView(asset: asset, photoSearcher: photoSearcher)
            }
        }
    }

    private var thumbSize: CGSize {
        let side = 180 * min(displayScale, 3)
        return CGSize(width: side, height: side)
    }
}

struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    private var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = 20
        scrollView.minimumZoomScale = 1
        scrollView.bouncesZoom = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false

        let hostedView = context.coordinator.hostingController.view!
        hostedView.backgroundColor = .clear
        hostedView.translatesAutoresizingMaskIntoConstraints = true
        hostedView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostedView.frame = scrollView.bounds
        scrollView.addSubview(hostedView)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        return scrollView
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hostingController: UIHostingController(rootView: content))
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var hostingController: UIHostingController<Content>

        init(hostingController: UIHostingController<Content>) {
            self.hostingController = hostingController
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            hostingController.view
        }

        @objc func doubleTapped(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: hostingController.view)
                let size = CGSize(width: scrollView.bounds.width / 3, height: scrollView.bounds.height / 3)
                scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
