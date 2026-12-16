//
//  QueryPrompt.swift
//  Queryable
//
//  Prompt and answer cleanup for the query-rewriting LLM.
//

import Foundation

enum QueryPrompt {
    static let modelID = "Qwen3-1.7B-4bit"
    static let modelTitle = "Qwen3 1.7B (4-бит)"

    static let system = """
    You turn photo-search queries into English for an image search engine (CLIP).
    The user types, usually in Russian, what they remember about a photo in their gallery.
    Write one short English phrase that describes what is visible in such a photo: objects, people, animals, place, colours, weather, time of day.
    Rules:
    - Translate the meaning, not word by word. Use plain, concrete words. Slang becomes normal English.
    - Do not add things the user did not mention.
    - Keep text that should be written in the photo (signs, labels, brands) as it is.
    - Drop people's names; describe the person instead (Маша → a girl).
    - Words like selfie, meme, screenshot stay as they are.
    - Reply with the English phrase only.

    Examples:
    кот спит на диване → a cat sleeping on a sofa
    мы с друзьями на шашлыках → friends having a barbecue outdoors
    скрин переписки → a screenshot of a chat conversation
    закат на море → sunset over the sea
    чек из магазина → a store receipt
    моя тачка зимой → a car covered in snow in winter
    жрачка на столе → food on a table
    """

    static func user(_ query: String) -> String {
        query
    }

    /// Strips reasoning blocks, quotes, labels and anything after the first line.
    static func clean(_ raw: String) -> String {
        var text = raw
        while let open = text.range(of: "<think>") {
            if let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) {
                text.removeSubrange(open.lowerBound..<close.upperBound)
            } else {
                text.removeSubrange(open.lowerBound..<text.endIndex)
            }
        }
        let line = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        var result = line
        if let arrow = result.range(of: "→") {
            result = String(result[arrow.upperBound...])
        }
        for prefix in ["English:", "Answer:", "Query:", "Caption:"] where result.lowercased().hasPrefix(prefix.lowercased()) {
            result = String(result.dropFirst(prefix.count))
        }
        let quotes = CharacterSet(charactersIn: "\"'«»“”„`*")
        result = result.trimmingCharacters(in: quotes.union(.whitespaces))
        if result.hasSuffix(".") {
            result.removeLast()
        }
        if result.count > 240 {
            result = String(result.prefix(240))
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
