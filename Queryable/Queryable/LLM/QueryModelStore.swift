//
//  QueryModelStore.swift
//  Queryable
//
//  Downloads the query-translation LLM once (≈1 GB) into Application Support.
//  Tries Hugging Face first, then the mirror; resumes interrupted files.
//

import Foundation
import UIKit

@MainActor
final class QueryModelStore: ObservableObject {
    static let shared = QueryModelStore()

    enum State: Equatable {
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }

    struct ModelFile {
        let name: String
        let size: Int64
    }

    static let folderName = "Qwen3-1.7B-4bit"
    static let repo = "mlx-community/Qwen3-1.7B-4bit"
    static let revision = "3b1b1768f8f8cf8351c712464f906e86c2b8269e"

    nonisolated static let files: [ModelFile] = [
        ModelFile(name: "config.json", size: 937),
        ModelFile(name: "added_tokens.json", size: 707),
        ModelFile(name: "special_tokens_map.json", size: 613),
        ModelFile(name: "tokenizer_config.json", size: 9706),
        ModelFile(name: "model.safetensors.index.json", size: 49731),
        ModelFile(name: "merges.txt", size: 1671853),
        ModelFile(name: "vocab.json", size: 2776833),
        ModelFile(name: "tokenizer.json", size: 11422654),
        ModelFile(name: "model.safetensors", size: 968080210),
    ]

    nonisolated static var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.size }
    }

    private static let sources: [(name: String, base: String)] = [
        ("Hugging Face", "https://huggingface.co/\(repo)/resolve/\(revision)/"),
        ("зеркало fuckmmw.space", "https://fuckmmw.space/repo/models/\(folderName)/"),
    ]

    @Published private(set) var state: State
    @Published private(set) var receivedBytes: Int64 = 0
    @Published private(set) var sourceName = ""

    private var downloadTask: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 6 * 3600
        configuration.waitsForConnectivity = true
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private init() {
        state = Self.isInstalled ? .installed : .notInstalled
    }

    var progress: Double {
        Double(receivedBytes) / Double(max(Self.totalBytes, 1))
    }

    var isDownloading: Bool { state == .downloading }

    // MARK: - Locations

    nonisolated static var rootFolder: URL {
        URL.applicationSupportDirectory.appending(path: "QueryLLM", directoryHint: .isDirectory)
    }

    nonisolated static var modelFolder: URL {
        rootFolder.appending(path: folderName, directoryHint: .isDirectory)
    }

    private nonisolated static var markerURL: URL {
        modelFolder.appending(path: ".complete")
    }

    nonisolated static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: markerURL.path)
    }

    /// Folder for the MLX loader, or nil while the model is not downloaded.
    nonisolated static var installedFolder: URL? {
        isInstalled ? modelFolder : nil
    }

    // MARK: - Actions

    func download() {
        guard state != .downloading, !Self.isInstalled else { return }
        state = .downloading
        receivedBytes = 0
        UIApplication.shared.isIdleTimerDisabled = true
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "model-download") { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
        downloadTask = Task { [weak self] in
            await self?.runDownload()
        }
    }

    func cancel() {
        downloadTask?.cancel()
    }

    func delete() {
        cancel()
        Task {
            await QueryRewriter.shared.unload()
            try? FileManager.default.removeItem(at: Self.rootFolder)
            state = .notInstalled
            receivedBytes = 0
            AppLog.shared.append("Модель перевода удалена")
        }
    }

    // MARK: - Download

    private func runDownload() async {
        let started = Date()
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
            downloadTask = nil
        }
        do {
            try prepareFolder()
            var done: Int64 = 0
            for file in Self.files {
                try Task.checkCancellation()
                let destination = Self.modelFolder.appending(path: file.name)
                if Self.size(of: destination) != file.size {
                    try await fetch(file, to: destination, alreadyDone: done)
                }
                done += file.size
                receivedBytes = done
            }
            FileManager.default.createFile(atPath: Self.markerURL.path, contents: Data())
            state = .installed
            let minutes = Date().timeIntervalSince(started) / 60
            AppLog.shared.append("Модель перевода скачана (\(sourceName), \(String(format: "%.1f", minutes)) мин)")
            Task.detached(priority: .utility) {
                await QueryRewriter.shared.preload()
            }
        } catch is CancellationError {
            state = .notInstalled
            AppLog.shared.append("Скачивание модели отменено")
        } catch {
            let message = QueryRewriter.describe(error)
            state = .failed(message)
            AppLog.shared.append("Модель не скачалась: \(message)")
        }
    }

    private func prepareFolder() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: Self.modelFolder, withIntermediateDirectories: true)
        var root = Self.rootFolder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)

        let present = Self.files.reduce(Int64(0)) { sum, file in
            Self.size(of: Self.modelFolder.appending(path: file.name)) == file.size ? sum + file.size : sum
        }
        let needed = Self.totalBytes - present + 200_000_000
        let home = URL.homeDirectory
        if let available = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, available < needed {
            let gb = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
            throw DownloadError.noSpace(gb)
        }
    }

    private func fetch(_ file: ModelFile, to destination: URL, alreadyDone: Int64) async throws {
        var lastError: Error = DownloadError.allSourcesFailed
        for source in Self.sources {
            guard let url = URL(string: source.base + file.name) else { continue }
            sourceName = source.name
            var resumeData: Data?
            for attempt in 1...4 {
                try Task.checkCancellation()
                do {
                    try await downloadOnce(url: url, resumeData: resumeData, file: file, to: destination, alreadyDone: alreadyDone)
                    return
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as URLError where error.code == .cancelled && Task.isCancelled {
                    throw CancellationError()
                } catch let error as URLError {
                    resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                    lastError = error
                    AppLog.shared.append("\(file.name) с «\(source.name)», попытка \(attempt): \(error.localizedDescription)")
                } catch {
                    resumeData = nil
                    lastError = error
                    AppLog.shared.append("\(file.name) с «\(source.name)», попытка \(attempt): \(QueryRewriter.describe(error))")
                    if case DownloadError.httpStatus = error { break }
                }
                try await Task.sleep(for: .seconds(Double(attempt) * 2))
            }
        }
        throw lastError
    }

    private func downloadOnce(url: URL, resumeData: Data?, file: ModelFile, to destination: URL, alreadyDone: Int64) async throws {
        let catcher = TaskCatcher()
        let poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if let task = catcher.task {
                    let current = max(task.countOfBytesReceived, 0)
                    self?.receivedBytes = alreadyDone + min(current, file.size)
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        defer { poller.cancel() }

        let (temporary, response): (URL, URLResponse)
        if let resumeData {
            (temporary, response) = try await session.download(resumeFrom: resumeData, delegate: catcher)
        } else {
            (temporary, response) = try await session.download(for: URLRequest(url: url), delegate: catcher)
        }
        defer { try? FileManager.default.removeItem(at: temporary) }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.httpStatus(http.statusCode)
        }
        let size = Self.size(of: temporary)
        guard size == file.size else {
            throw DownloadError.wrongSize(file.name, size ?? 0, file.size)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    nonisolated static func size(of url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    enum DownloadError: LocalizedError {
        case noSpace(String)
        case httpStatus(Int)
        case wrongSize(String, Int64, Int64)
        case allSourcesFailed

        var errorDescription: String? {
            switch self {
            case .noSpace(let needed): return "Не хватает места на телефоне: нужно примерно \(needed)."
            case .httpStatus(let code): return "Сервер ответил кодом \(code)."
            case .wrongSize(let name, let got, let expected): return "\(name): пришло \(got) байт вместо \(expected)."
            case .allSourcesFailed: return "Не получилось скачать ни с одного источника."
            }
        }
    }
}

/// Keeps a reference to the URLSessionTask so its byte counter can be read for progress.
private final class TaskCatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: URLSessionTask?

    var task: URLSessionTask? {
        lock.lock()
        defer { lock.unlock() }
        return storedTask
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        lock.lock()
        storedTask = task
        lock.unlock()
    }
}
