//
//  BuildIndexView.swift
//  Queryable
//
//  Indexing screen: counts new photos, runs the image encoder over them, shows progress.
//

import SwiftUI

struct BuildIndexView: View {
    @ObservedObject var photoSearcher: PhotoSearcher
    let onDone: () -> Void

    var body: some View {
        Group {
            switch photoSearcher.buildIndexCode {
            case .DEFAULT, .LOADING_PHOTOS:
                ProgressView("Считаю фото…")
            case .PHOTOS_LOADED:
                StartBuildView(photoSearcher: photoSearcher, onDone: onDone)
            case .LOADING_MODEL:
                ProgressView("Загружаю модель…")
                    .task {
                        await photoSearcher.loadImageIncoder()
                    }
            case .IS_BUILDING_INDEX:
                BuildingIndexView(photoSearcher: photoSearcher)
                    .task {
                        UIApplication.shared.isIdleTimerDisabled = true
                        await photoSearcher.buildIndex()
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
            case .BUILD_FINISHED:
                BuildFinishView(photoSearcher: photoSearcher, onDone: onDone)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Индекс")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(photoSearcher.buildIndexCode == .IS_BUILDING_INDEX || photoSearcher.buildIndexCode == .LOADING_MODEL)
        .task {
            switch photoSearcher.buildIndexCode {
            case .DEFAULT, .BUILD_FINISHED, .PHOTOS_LOADED:
                await photoSearcher.fetchPhotos()
            default:
                break
            }
        }
    }
}

struct StartBuildView: View {
    @ObservedObject var photoSearcher: PhotoSearcher
    let onDone: () -> Void

    private var newPhotos: Int { max(photoSearcher.totalUnIndexedPhotosNum, 0) }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if photoSearcher.photoAccessDenied {
                    ContentUnavailableView {
                        Label("Нет доступа к фото", systemImage: "lock.circle")
                    } description: {
                        Text("Разреши доступ к фото в Настройках iOS, иначе искать будет не по чему.")
                    } actions: {
                        Button("Открыть Настройки") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.glassProminent)
                    }
                } else {
                    VStack(spacing: 6) {
                        Text(newPhotos.formatted())
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(newPhotos > 0 ? "фото ещё не в индексе" : "новых фото нет")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("Уже в индексе: \(photoSearcher.indexedCount.formatted())")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .glassEffect(.regular, in: .rect(cornerRadius: 30))

                    if ProcessInfo.processInfo.isLowPowerModeEnabled && newPhotos > 300 {
                        Label("Выключи режим энергосбережения — с ним индексация может прерваться.", systemImage: "battery.25percent")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Label("Всё считается на телефоне, без интернета", systemImage: "wifi.slash")
                        Label("Пока идёт индексация, не сворачивай приложение", systemImage: "iphone")
                        Label("Примерно 1–3 минуты на каждые 1000 фото", systemImage: "timer")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if newPhotos > 0 {
                        Button {
                            photoSearcher.changeState(from: .PHOTOS_LOADED, to: .LOADING_MODEL)
                        } label: {
                            Text("Индексировать")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                    } else {
                        Button {
                            onDone()
                        } label: {
                            Text("К поиску")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            }
            .padding()
        }
    }
}

struct BuildingIndexView: View {
    @ObservedObject var photoSearcher: PhotoSearcher

    private var done: Int { max(photoSearcher.curIndexingNums, 0) }
    private var total: Int { max(photoSearcher.totalUnIndexedPhotosNum, 1) }

    var body: some View {
        VStack(spacing: 24) {
            Image(uiImage: photoSearcher.curShowingPhoto)
                .resizable()
                .scaledToFill()
                .frame(width: 240, height: 240)
                .clipShape(.rect(cornerRadius: 32))
                .shadow(color: .black.opacity(0.15), radius: 20, y: 10)
                .animation(.easeInOut(duration: 0.25), value: done)

            VStack(spacing: 10) {
                ProgressView(value: Double(min(done, total)), total: Double(total))
                    .progressViewStyle(.linear)
                Text("\(min(done, total).formatted()) из \(total.formatted())")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                Text("Индексация идёт на телефоне. Не сворачивай приложение, пока не закончится.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
        }
        .padding()
    }
}

struct BuildFinishView: View {
    @ObservedObject var photoSearcher: PhotoSearcher
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: photoSearcher.buildIndexCode)
            Text("Готово")
                .font(.largeTitle.bold())
            Text("В индексе \(photoSearcher.indexedCount.formatted()) фото")
                .foregroundStyle(.secondary)
            Button {
                photoSearcher.searchResultCode = .MODEL_PREPARED
                onDone()
            } label: {
                Text("К поиску")
                    .font(.headline)
                    .frame(maxWidth: 260)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding()
    }
}
