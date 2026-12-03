import Foundation

/// Home interaction rules. Keep guest models, signing and display implementation
/// outside this file so LiveContainer can be updated independently.
enum BloomBoxHomeAppPolicy {
    static let fallbackCategories = ["Games", "Ports", "Tools"]

    static func matching<T>(
        _ apps: [T], query: String, title: (T) -> String, bundleID: (T) -> String
    ) -> [T] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return apps }
        return apps.filter {
            title($0).localizedCaseInsensitiveContains(term) ||
                bundleID($0).localizedCaseInsensitiveContains(term)
        }
    }

    // Stable partition when the user keeps the original ordering.
    static func gameOrder<T>(_ entries: [T], hidden: Set<String>, favorites: Set<String>,
                             alphabetical: Bool, key: (T) -> String, title: (T) -> String) -> [T] {
        if hidden.isEmpty && favorites.isEmpty && !alphabetical { return entries }
        let visible = hidden.isEmpty ? entries : entries.filter { !hidden.contains(key($0)) }
        if !alphabetical {
            guard !favorites.isEmpty else { return visible }
            var first: [T] = [], rest: [T] = []
            for item in visible {
                if favorites.contains(key(item)) { first.append(item) }
                else { rest.append(item) }
            }
            first.append(contentsOf: rest)
            return first
        }
        return visible.enumerated().sorted { lhs, rhs in
            let left = favorites.contains(key(lhs.element))
            let right = favorites.contains(key(rhs.element))
            if left != right { return left }
            let compare = title(lhs.element).localizedStandardCompare(title(rhs.element))
            return compare == .orderedSame ? lhs.offset < rhs.offset : compare == .orderedAscending
        }.map(\.element)
    }

    static func favorites(from json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    static func toggledFavorite(_ key: String, in json: String) -> String {
        guard !key.isEmpty else { return json }
        var keys = favorites(from: json)
        if keys.contains(key) {
            keys.removeAll { $0 == key }
        } else {
            keys.append(key)
        }
        return encode(keys) ?? json
    }

    static func categoryNames(from json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8)))
            ?? fallbackCategories
    }

    static func addingCategory(_ name: String, to json: String) -> String {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized.count <= 30 else { return json }
        var names = categoryNames(from: json)
        if !names.contains(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) {
            names.append(normalized)
        }
        return encode(names) ?? json
    }

    static func assignedCategories(from json: String) -> [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
    }

    static func assigningCategory(_ value: String?, to key: String, in json: String) -> String {
        guard !key.isEmpty else { return json }
        var values = assignedCategories(from: json)
        values[key] = value
        return encode(values) ?? json
    }

    private static func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
