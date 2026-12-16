//
//  QueryRewriter.swift
//  Queryable
//
//  The MobileCLIP text encoder only understands English. A small on-device LLM
//  (bundled in QueryLLM/, run with MLX) turns a query in any language into a
//  short English description of the photo. It rewrites by meaning, not word by
//  word: «мы на шашлыках» becomes "friends having a barbecue outdoors".
//

import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers

enum QuerySettings {
    static let rewriteKey = "aiRewriteQuery"
    static let rewriteEnglishKey = "aiRewriteEnglish"

    /// Rewrite non-English queries with the LLM (on by default).
    static var rewriteEnabled: Bool {
        UserDefaults.standard.object(forKey: rewriteKey) as? Bool ?? true
    }

    /// Also polish queries that are already in English (off by default).
    static var rewriteEnglish: Bool {
        UserDefaults.standard.bool(forKey: rewriteEnglishKey)
    }
}

actor QueryRewriter {
    static let shared = QueryRewriter()

    /// Folder inside the app bundle with config.json, tokenizer files and model.safetensors.
    static let bundleFolderName = "QueryLLM"
    /// Shown in Settings.
    static let modelTitle = QueryPrompt.modelTitle

    enum Failure: LocalizedError {
        case missingModel
        case emptyAnswer

        var errorDescription: String? {
            switch self {
            case .missingModel: return "В приложении нет модели перевода (папка QueryLLM)."
            case .emptyAnswer: return "Модель вернула пустой ответ."
            }
        }
    }

    private var container: ModelContainer?
    private var loadTask: Task<ModelContainer, Error>?
    private var cache: [String: String] = [:]

    var isLoaded: Bool { container != nil }

    /// Whether this query goes through the LLM before CLIP.
    nonisolated static func shouldRewrite(_ text: String) -> Bool {
        guard QuerySettings.rewriteEnabled else { return false }
        if QuerySettings.rewriteEnglish { return true }
        return containsNonLatinLetters(text)
    }

    nonisolated static func containsNonLatinLetters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            guard scalar.properties.isAlphabetic else { return false }
            let latin = scalar.value < 0x0250 || (0x1E00...0x1EFF).contains(scalar.value)
            return !latin
        }
    }

    nonisolated static var modelFolder: URL? {
        Bundle.main.url(forResource: bundleFolderName, withExtension: nil)
    }

    func preload() async {
        do {
            _ = try await loadedContainer()
        } catch {
            await AppLog.add("Модель перевода не загрузилась: \(Self.describe(error))")
        }
    }

    /// Frees the model's memory (memory warning, photo indexing).
    func unload() {
        loadTask?.cancel()
        loadTask = nil
        if container != nil {
            container = nil
            MLX.Memory.clearCache()
        }
    }

    func rewrite(_ query: String) async -> Result<String, Error> {
        let key = query.lowercased()
        if let cached = cache[key] {
            return .success(cached)
        }
        let started = Date()
        do {
            let wasLoaded = container != nil
            let container = try await loadedContainer()
            let loadedAt = Date()
            let session = ChatSession(
                container,
                instructions: QueryPrompt.system,
                generateParameters: GenerateParameters(maxTokens: 60, temperature: 0, topP: 1),
                additionalContext: ["enable_thinking": false])
            var answer = ""
            for try await piece in session.streamResponse(to: QueryPrompt.user(query)) {
                answer += piece
                if answer.count > 600 { break }
            }
            let cleaned = QueryPrompt.clean(answer)
            guard !cleaned.isEmpty else { throw Failure.emptyAnswer }
            cache[key] = cleaned
            MLX.Memory.clearCache()

            let total = Int(Date().timeIntervalSince(started) * 1000)
            let generation = Int(Date().timeIntervalSince(loadedAt) * 1000)
            let loadNote = wasLoaded ? "" : ", загрузка модели \(total - generation) мс"
            await AppLog.add("«\(query)» → «\(cleaned)» (\(generation) мс\(loadNote))")
            return .success(cleaned)
        } catch {
            await AppLog.add("«\(query)»: перевод не удался — \(Self.describe(error))")
            return .failure(error)
        }
    }

    private func loadedContainer() async throws -> ModelContainer {
        if let container { return container }
        if let loadTask { return try await loadTask.value }
        guard let folder = Self.modelFolder else { throw Failure.missingModel }

        let task = Task<ModelContainer, Error> {
            MLX.Memory.cacheLimit = 16 * 1024 * 1024
            let configuration = ModelConfiguration(
                id: QueryPrompt.modelID, extraEOSTokens: ["<|im_end|>"])
            return try await LLMModelFactory.shared.loadContainer(
                from: BundledModelDownloader(folder: folder),
                using: TransformersTokenizerLoader(),
                configuration: configuration,
                progressHandler: { _ in })
        }
        loadTask = task
        do {
            let loaded = try await task.value
            if loadTask != nil {
                container = loaded
            }
            loadTask = nil
            return loaded
        } catch {
            loadTask = nil
            throw error
        }
    }

    nonisolated static func describe(_ error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription {
            return localized
        }
        return String(describing: error)
    }
}

// MARK: - Bridges to the MLX loader and the Hugging Face tokenizer

/// Hands the model bundled in the app to the MLX loader; never touches the network.
private struct BundledModelDownloader: MLXLMCommon.Downloader {
    let folder: URL

    func download(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        let progress = Progress(totalUnitCount: 1)
        progress.completedUnitCount = 1
        progressHandler(progress)
        return folder
    }
}

struct TransformersTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let upstream = try await AutoTokenizer.from(modelFolder: directory)
        return TokenizerBridge(upstream: upstream)
    }
}

private struct TokenizerBridge: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(
                messages: messages, tools: tools, additionalContext: additionalContext)
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
