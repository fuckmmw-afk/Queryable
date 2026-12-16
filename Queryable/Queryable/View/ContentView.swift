//
//  ContentView.swift
//  Queryable
//
//  Root screen: search field in the bottom bar, results grid, index and settings.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var searcher = PhotoSearcher()
    @State private var query = ""
    @State private var showSettings = false
    @State private var showIndex = false
    @Namespace private var zoom
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            SearchScreen(searcher: searcher, showIndex: $showIndex, zoom: zoom, onSubmit: submit)
                .navigationTitle("Поиск по фото")
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showIndex = true
                        } label: {
                            Label("Индекс", systemImage: "square.stack.3d.up")
                        }
                        .accessibilityLabel("Индекс фото")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Label("Настройки", systemImage: "gearshape")
                        }
                    }
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
                .searchable(text: $query, prompt: "Опиши фото словами")
                .onSubmit(of: .search) {
                    submit(query)
                }
                .onChange(of: query) { _, newValue in
                    if newValue.trimmingCharacters(in: .whitespaces).isEmpty, !searcher.typedQuery.isEmpty {
                        searcher.resetSearch()
                    }
                }
                .navigationDestination(for: PhotoAsset.self) { asset in
                    PhotoView(asset: asset, photoSearcher: searcher)
                        .navigationTransition(.zoom(sourceID: asset.id, in: zoom))
                }
                .navigationDestination(isPresented: $showIndex) {
                    BuildIndexView(photoSearcher: searcher) {
                        showIndex = false
                        if !searcher.typedQuery.isEmpty {
                            submit(searcher.typedQuery)
                        }
                    }
                }
                .sheet(isPresented: $showSettings) {
                    ConfigView(openIndex: {
                        showSettings = false
                        showIndex = true
                    })
                    .environmentObject(searcher)
                }
        }
        .task {
            await searcher.prepareModelForSearch()
            if UserDefaults.standard.bool(forKey: searcher.KEY_HAS_ACCESS_TO_PHOTOS) {
                await searcher.fetchPhotos()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await QueryRewriter.shared.unload() }
        }
        .onChange(of: scenePhase) { _, phase in
            // The LLM takes about a gigabyte: free it in the background so iOS does not kill the app.
            if phase == .background {
                Task { await QueryRewriter.shared.unload() }
            } else if phase == .active, QuerySettings.rewriteEnabled, searcher.buildIndexCode != .IS_BUILDING_INDEX,
                      searcher.searchResultCode != .DEFAULT {
                Task.detached(priority: .utility) { await QueryRewriter.shared.preload() }
            }
        }
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if query != trimmed {
            query = trimmed
        }
        Task {
            await searcher.submit(query: trimmed)
        }
    }
}

/// Content under the navigation bar, by search state.
struct SearchScreen: View {
    @ObservedObject var searcher: PhotoSearcher
    @Binding var showIndex: Bool
    let zoom: Namespace.ID
    let onSubmit: (String) -> Void

    var body: some View {
        Group {
            switch searcher.searchResultCode {
            case .DEFAULT:
                ProgressView("Загружаю модель…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .NEVER_INDEXED:
                ScrollView {
                    OnboardingCard(accessDenied: searcher.photoAccessDenied) {
                        showIndex = true
                    }
                    .padding()
                }
            case .MODEL_PREPARED:
                HomeView(searcher: searcher, showIndex: $showIndex, onPick: onSubmit)
            case .IS_SEARCHING:
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                    Text(searcher.isRewritingQuery ? "Понимаю запрос…" : "Ищу среди \(searcher.indexedCount.formatted()) фото…")
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.default, value: searcher.isRewritingQuery)
            case .NO_RESULT:
                ContentUnavailableView.search(text: searcher.typedQuery)
            case .HAS_RESULT:
                ResultsGrid(searcher: searcher, zoom: zoom, showIndex: $showIndex)
            }
        }
    }
}
