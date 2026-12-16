//
//  SearchResultsView.swift
//  Queryable
//
//  Start screen, onboarding and the results grid.
//

import SwiftUI
import Photos

// MARK: - Start screen

struct HomeView: View {
    @ObservedObject var searcher: PhotoSearcher
    @Binding var showIndex: Bool
    let onPick: (String) -> Void
    @State private var recent: [String] = RecentQueries.all

    private let ideas = [
        "кот спит на подоконнике", "закат на море", "скрин переписки",
        "мы на шашлыках", "собака в снегу", "ночной город из окна",
        "торт со свечками", "чек из магазина", "селфи в зеркале",
        "ёлка с гирляндами", "горы в тумане", "документы",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                IndexStatusCard(searcher: searcher, showIndex: $showIndex)

                if !recent.isEmpty {
                    ChipSection(title: "Недавние", items: recent, systemImage: "clock.arrow.circlepath", onPick: onPick) {
                        RecentQueries.clear()
                        withAnimation { recent = [] }
                    }
                }

                ChipSection(title: "Попробуй", items: ideas, systemImage: "sparkle.magnifyingglass", onPick: onPick)

                Label("Пиши как помнишь, хоть по-русски, хоть сленгом: запрос переведёт модель на телефоне. В сеть ничего не уходит.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .onAppear { recent = RecentQueries.all }
    }
}

struct IndexStatusCard: View {
    @ObservedObject var searcher: PhotoSearcher
    @Binding var showIndex: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: newPhotos > 0 ? "photo.badge.plus" : "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(newPhotos > 0 ? Color.orange : Color.green)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("В индексе \(searcher.indexedCount.formatted()) фото")
                    .font(.headline)
                Text(newPhotos > 0 ? "\(newPhotos.formatted()) новых ещё не ищутся" : "Все фото доступны для поиска")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if newPhotos > 0 {
                Button("Добавить") {
                    showIndex = true
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    private var newPhotos: Int {
        max(searcher.totalUnIndexedPhotosNum, 0)
    }
}

struct ChipSection: View {
    let title: String
    let items: [String]
    let systemImage: String
    let onPick: (String) -> Void
    var onClear: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Spacer()
                if let onClear {
                    Button("Очистить", action: onClear)
                        .font(.subheadline)
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Button {
                        onPick(item)
                    } label: {
                        Text(item)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }
}

/// Lays chips out in rows, wrapping to the next line when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Onboarding

struct OnboardingCard: View {
    let accessDenied: Bool
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "photo.stack")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.tint)
            Text("Сначала проиндексируй фото")
                .font(.title2.bold())
            Text("Приложение один раз просмотрит галерею и запомнит, что на каждом снимке. После этого искать можно обычными словами.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                Label("Всё считается на телефоне, без интернета", systemImage: "wifi.slash")
                Label("Делается один раз, может занять несколько минут", systemImage: "timer")
                Label("Новые фото потом добавляются кнопкой «Индекс»", systemImage: "arrow.clockwise")
            }
            .font(.subheadline)

            if accessDenied {
                Label("Нет доступа к фото. Разреши его в Настройках iOS.", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Открыть Настройки")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }

            Button(action: onStart) {
                Text("Начать")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(22)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }
}

// MARK: - Results

struct ResultsGrid: View {
    @ObservedObject var searcher: PhotoSearcher
    let zoom: Namespace.ID
    @Binding var showIndex: Bool

    @Environment(\.displayScale) private var displayScale
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 200), spacing: 3)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                QueryHeader(searcher: searcher)
                    .padding(.horizontal)

                if let first = searcher.searchResultPhotoAssets.first {
                    NavigationLink(value: first) {
                        PhotoItemView(asset: first, cache: searcher.photoCollection.cache, imageSize: CGSize(width: 1200, height: 1200))
                            .frame(maxWidth: .infinity)
                            .frame(height: 300)
                            .clipShape(.rect(cornerRadius: 28))
                            .overlay(alignment: .topLeading) {
                                Label("Лучшее совпадение", systemImage: "star.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .glassEffect(.regular, in: .capsule)
                                    .padding(12)
                            }
                            .contentShape(.rect(cornerRadius: 28))
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: first.id, in: zoom)
                    .padding(.horizontal)
                }

                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(searcher.searchResultPhotoAssets.dropFirst()) { asset in
                        NavigationLink(value: asset) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    PhotoItemView(asset: asset, cache: searcher.photoCollection.cache, imageSize: thumbSize)
                                }
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay(alignment: .bottomLeading) {
                                    if asset.isFavorite {
                                        Image(systemName: "heart.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white)
                                            .shadow(radius: 3)
                                            .padding(5)
                                    }
                                }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: asset.id, in: zoom)
                    }
                }
                .padding(.horizontal, 3)

                if searcher.totalUnIndexedPhotosNum > 0 {
                    Button {
                        showIndex = true
                    } label: {
                        Label("\(searcher.totalUnIndexedPhotosNum.formatted()) новых фото не в индексе — добавить", systemImage: "photo.badge.plus")
                            .font(.subheadline)
                    }
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity)
                    .padding()
                }
            }
            .padding(.bottom, 20)
        }
    }

    private var thumbSize: CGSize {
        let side = 200 * min(displayScale, 3)
        return CGSize(width: side, height: side)
    }
}

/// Shows what was actually searched when the query was rewritten.
struct QueryHeader: View {
    @ObservedObject var searcher: PhotoSearcher

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(searcher.searchResultPhotoAssets.count) фото")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let english = searcher.modelQuery {
                Label {
                    Text(english)
                        .font(.subheadline)
                        .textSelection(.enabled)
                } icon: {
                    Image(systemName: "character.bubble")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                .accessibilityLabel("Искал как: \(english)")
            }
            if let failure = searcher.rewriteFailure {
                Label("Запрос не переведён, искал как есть: \(failure)", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }
}
