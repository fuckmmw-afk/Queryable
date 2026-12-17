//
//  ConfigView.swift
//  Queryable
//
//  Settings: query translation, number of results, index, iCloud, journal, about.
//

import SwiftUI

struct ConfigView: View {
    let openIndex: () -> Void

    @EnvironmentObject private var photoSearcher: PhotoSearcher
    @ObservedObject private var log = AppLog.shared
    @ObservedObject private var modelStore = QueryModelStore.shared
    @State private var confirmModelDelete = false
    @Environment(\.dismiss) private var dismiss

    @AppStorage(QuerySettings.rewriteKey) private var rewriteEnabled = true
    @AppStorage(QuerySettings.rewriteEnglishKey) private var rewriteEnglish = false
    @AppStorage("HAS_NETWORK_PERMISSION") private var allowICloud = false

    @State private var resultsCount: Double = 120
    @State private var testQuery = ""
    @State private var testResult: String?
    @State private var isTesting = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $rewriteEnabled) {
                        Label("Понимать запросы на русском", systemImage: "character.bubble")
                    }
                    if rewriteEnabled {
                        Toggle(isOn: $rewriteEnglish) {
                            Label("Улучшать и английские", systemImage: "wand.and.stars")
                        }
                    }
                } header: {
                    Text("Перевод запроса")
                } footer: {
                    Text("Модель поиска понимает только английский. Модель \(QueryRewriter.modelTitle) прямо на телефоне переписывает запрос в английское описание фото — по смыслу, а не дословно. Интернет нужен только чтобы один раз скачать модель.")
                }

                if rewriteEnabled {
                    Section {
                        switch modelStore.state {
                        case .installed:
                            LabeledContent(QueryRewriter.modelTitle, value: "скачана · \(ModelSizeText.total)")
                            Button("Удалить модель", role: .destructive) {
                                confirmModelDelete = true
                            }
                        case .downloading:
                            VStack(alignment: .leading, spacing: 8) {
                                ProgressView(value: modelStore.progress)
                                Text("\(ModelSizeText.progress(modelStore.receivedBytes)) · \(modelStore.sourceName)")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Button("Отменить", role: .destructive) {
                                modelStore.cancel()
                            }
                        case .notInstalled, .failed:
                            LabeledContent(QueryRewriter.modelTitle, value: "не скачана")
                            if case .failed(let message) = modelStore.state {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                            Button {
                                modelStore.download()
                            } label: {
                                Label("Скачать (\(ModelSizeText.total))", systemImage: "arrow.down.circle")
                            }
                        }
                    } header: {
                        Text("Модель перевода")
                    } footer: {
                        Text("Качается один раз с Hugging Face (если не открывается — с зеркала fuckmmw.space) и хранится на телефоне. Докачивается после обрыва.")
                    }
                    .confirmationDialog("Удалить модель перевода?", isPresented: $confirmModelDelete, titleVisibility: .visible) {
                        Button("Удалить", role: .destructive) {
                            modelStore.delete()
                        }
                    } message: {
                        Text("Освободится \(ModelSizeText.total). Русские запросы будут искаться без перевода, пока не скачаешь снова.")
                    }
                }

                if rewriteEnabled && modelStore.state == .installed {
                    Section("Проверить перевод") {
                        HStack {
                            TextField("например, «мы на шашлыках»", text: $testQuery)
                                .submitLabel(.go)
                                .onSubmit(runTest)
                            if isTesting {
                                ProgressView()
                            } else {
                                Button("Перевести", action: runTest)
                                    .disabled(testQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                        if let testResult {
                            Text(testResult)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Показывать фото")
                            Spacer()
                            Text("\(Int(resultsCount))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $resultsCount, in: 20...1000, step: 20)
                            .onChange(of: resultsCount) { _, newValue in
                                photoSearcher.TOPK_SIM = Int(newValue)
                            }
                    }
                } header: {
                    Text("Результаты")
                } footer: {
                    Text("Сколько самых похожих фото показывать на один запрос.")
                }

                Section {
                    LabeledContent("В индексе", value: "\(photoSearcher.indexedCount.formatted()) фото")
                    if photoSearcher.totalUnIndexedPhotosNum > 0 {
                        LabeledContent("Новых", value: photoSearcher.totalUnIndexedPhotosNum.formatted())
                    }
                    Button {
                        openIndex()
                    } label: {
                        Label("Обновить индекс", systemImage: "arrow.clockwise")
                    }
                    Toggle(isOn: $allowICloud) {
                        Label("Загружать оригиналы из iCloud", systemImage: "icloud.and.arrow.down")
                    }
                } header: {
                    Text("Фото")
                } footer: {
                    Text("Интернет нужен только чтобы открыть в полном качестве фото, которое лежит в iCloud. Поиск и индексация работают без сети.")
                }

                Section {
                    if log.lines.isEmpty {
                        Text("Пусто")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(log.lines.suffix(30).reversed(), id: \.self) { line in
                            Text(line)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    HStack {
                        Button(copied ? "Скопировано" : "Скопировать всё") {
                            UIPasteboard.general.string = log.text
                            copied = true
                        }
                        .disabled(log.lines.isEmpty)
                        Spacer()
                        Button("Очистить", role: .destructive) {
                            log.clear()
                        }
                        .disabled(log.lines.isEmpty)
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text("Журнал")
                } footer: {
                    Text("Что модель сделала с запросами и сколько это заняло.")
                }

                Section("О приложении") {
                    LabeledContent("Версия", value: appVersion)
                    Link(destination: URL(string: "https://github.com/mazzzystar/Queryable")!) {
                        Label("Queryable — исходный код (MIT)", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Text("Поиск — MobileCLIP (Apple), перевод запросов — Qwen3 (Apache 2.0). Всё работает на устройстве.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Закрыть", systemImage: "xmark")
                    }
                }
            }
        }
        .onAppear {
            resultsCount = Double(photoSearcher.TOPK_SIM)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func runTest() {
        let text = testQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isTesting else { return }
        isTesting = true
        testResult = nil
        Task {
            let started = Date()
            let outcome = await QueryRewriter.shared.rewrite(text)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            switch outcome {
            case .success(let english):
                testResult = "→ \(english)  ·  \(ms) мс"
            case .failure(let error):
                testResult = "Ошибка: \(QueryRewriter.describe(error))"
            }
            isTesting = false
        }
    }
}
