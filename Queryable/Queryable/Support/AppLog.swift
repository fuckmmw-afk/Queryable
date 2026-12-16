//
//  AppLog.swift
//  Queryable
//
//  A short journal shown in Settings (query rewrites, model loading, errors),
//  so problems can be seen and copied right on the phone.
//

import Foundation
import SwiftUI

@MainActor
final class AppLog: ObservableObject {
    static let shared = AppLog()

    private static let storageKey = "appLogLines"
    private static let limit = 200

    @Published private(set) var lines: [String]

    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM HH:mm:ss"
        return formatter
    }()

    private init() {
        lines = UserDefaults.standard.stringArray(forKey: Self.storageKey) ?? []
    }

    static func add(_ message: String) async {
        await MainActor.run {
            shared.append(message)
        }
    }

    func append(_ message: String) {
        lines.append("\(formatter.string(from: Date()))  \(message)")
        if lines.count > Self.limit {
            lines.removeFirst(lines.count - Self.limit)
        }
        UserDefaults.standard.set(lines, forKey: Self.storageKey)
    }

    func clear() {
        lines = []
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    var text: String {
        lines.joined(separator: "\n")
    }
}

/// Recent search queries shown on the start screen.
enum RecentQueries {
    private static let key = "recentQueries"
    private static let limit = 8

    static var all: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func add(_ query: String) {
        var items = all.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        items.insert(query, at: 0)
        UserDefaults.standard.set(Array(items.prefix(limit)), forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
