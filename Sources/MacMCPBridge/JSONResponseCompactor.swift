import Foundation

/// Shrinks a JSON sidecar payload until it fits the public response budget
/// while keeping it valid JSON. A raw byte cut of a JSON document produces an
/// unparseable result (reported by ChatGPT as invalid JSON for a 25-message
/// `mail.search` page), so JSON payloads are reduced structurally instead:
///
/// 1. re-encode compactly;
/// 2. for `mail.search`, drop redundant per-message fields;
/// 3. shorten the longest free-text strings (never identifiers);
/// 4. drop trailing items of the largest list and fix its paging fields so the
///    caller can continue with `offset` instead of losing messages silently.
struct JSONResponseCompactor: Sendable {
    /// Strings never shortened, because a shortened handle cannot be used in a
    /// follow-up call such as `mail.read`.
    static let protectedKeys: Set<String> = [
        "message_id", "account_id", "revision", "mailbox", "folder", "id",
        "calendar_id", "event_id", "reminder_id", "list_id", "attachment_id",
        "part", "part_id", "filename", "date", "start", "end", "due"
    ]

    static let truncationMarker = "…[truncated]"

    let minimumStringLength: Int

    init(minimumStringLength: Int = 80) {
        self.minimumStringLength = minimumStringLength
    }

    /// Returns `nil` when `source` is not a JSON object or array; the caller
    /// then falls back to plain-text bounding.
    func compact(
        _ source: String,
        publicToolName: String,
        fits: (String) -> Bool
    ) -> String? {
        guard let data = source.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data),
              root is [String: Any] || root is [Any]
        else { return nil }

        var candidate = root
        if let encoded = Self.encode(candidate), fits(encoded) { return encoded }

        if publicToolName == "mail.search" {
            for stage in [MailSearchStage.redundantFields, .recipients] {
                candidate = Self.compactMailSearch(candidate, stage: stage)
                if let encoded = Self.encode(candidate), fits(encoded) { return encoded }
            }
        }

        let longest = Self.longestFreeText(candidate, key: nil)
        if longest > minimumStringLength {
            let capped = Self.capStrings(candidate, at: minimumStringLength, key: nil)
            if let encoded = Self.encode(capped), fits(encoded) {
                var lower = minimumStringLength
                var upper = longest - 1
                var best = encoded
                while lower <= upper {
                    let middle = lower + (upper - lower) / 2
                    if let attempt = Self.encode(Self.capStrings(candidate, at: middle, key: nil)),
                       fits(attempt) {
                        best = attempt
                        lower = middle + 1
                    } else {
                        upper = middle - 1
                    }
                }
                return best
            }
            candidate = capped
        }

        if let trimmed = Self.trimLargestList(candidate, fits: fits) {
            return trimmed
        }

        let note: [String: Any] = [
            "truncated": true,
            "note": "The result exceeded the MacMCP response budget. Narrow the request or use a smaller limit."
        ]
        return Self.encode(note) ?? "{}"
    }

    // MARK: - mail.search

    enum MailSearchStage {
        case redundantFields
        case recipients
    }

    static func compactMailSearch(_ root: Any, stage: MailSearchStage) -> Any {
        guard var object = root as? [String: Any],
              let messages = object["messages"] as? [Any]
        else { return root }
        let folder = object["folder"] as? String
        object["messages"] = messages.map { item -> Any in
            guard var message = item as? [String: Any] else { return item }
            switch stage {
            case .redundantFields:
                // `seen`, `flagged`, and `answered` already carry the flags.
                message.removeValue(forKey: "flags")
                if let folder, message["mailbox"] as? String == folder {
                    message.removeValue(forKey: "mailbox")
                }
                for key in ["flagged", "answered", "has_attachments"]
                where isFalse(message[key]) {
                    message.removeValue(forKey: key)
                }
            case .recipients:
                message.removeValue(forKey: "to")
                message.removeValue(forKey: "size_bytes")
            }
            return message
        }
        var omitted = (object["omitted_fields"] as? [String]) ?? []
        switch stage {
        case .redundantFields:
            omitted += ["flags", "mailbox when equal to folder", "false flagged/answered/has_attachments"]
        case .recipients:
            omitted += ["to", "size_bytes"]
        }
        object["omitted_fields"] = omitted
        return object
    }

    private static func isFalse(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID()
        else { return false }
        return !number.boolValue
    }

    // MARK: - Strings

    static func longestFreeText(_ value: Any, key: String?) -> Int {
        if let string = value as? String {
            if let key, protectedKeys.contains(key) { return 0 }
            return string.count
        }
        if let object = value as? [String: Any] {
            return object.map { longestFreeText($0.value, key: $0.key) }.max() ?? 0
        }
        if let array = value as? [Any] {
            return array.map { longestFreeText($0, key: key) }.max() ?? 0
        }
        return 0
    }

    static func capStrings(_ value: Any, at limit: Int, key: String?) -> Any {
        if let string = value as? String {
            if let key, protectedKeys.contains(key) { return string }
            guard string.count > limit else { return string }
            return String(string.prefix(limit)) + truncationMarker
        }
        if let object = value as? [String: Any] {
            var result: [String: Any] = [:]
            for (childKey, child) in object {
                result[childKey] = capStrings(child, at: limit, key: childKey)
            }
            return result
        }
        if let array = value as? [Any] {
            return array.map { capStrings($0, at: limit, key: key) }
        }
        return value
    }

    // MARK: - Lists

    private static func trimLargestList(_ root: Any, fits: (String) -> Bool) -> String? {
        let build: (Int) -> Any
        let count: Int
        if let array = root as? [Any] {
            count = array.count
            build = { Array(array.prefix($0)) }
        } else if let object = root as? [String: Any],
                  let (key, array) = largestList(in: object) {
            count = array.count
            build = { kept in trimmedObject(object, key: key, list: array, kept: kept) }
        } else {
            return nil
        }

        // Keep at least one item: an empty page with `has_more` and
        // `next_offset == offset` would make the caller retry the same offset
        // forever. When not even one item fits, return nil so the caller gets
        // the "narrow the request" note instead.
        var lower = 1
        var upper = count - 1
        var best: String?
        while lower <= upper {
            let middle = lower + (upper - lower) / 2
            if let encoded = encode(build(middle)), fits(encoded) {
                best = encoded
                lower = middle + 1
            } else {
                upper = middle - 1
            }
        }
        return best
    }

    private static func largestList(in object: [String: Any]) -> (String, [Any])? {
        object.compactMap { key, value -> (String, [Any], Int)? in
            guard let array = value as? [Any], !array.isEmpty else { return nil }
            return (key, array, encode(array)?.utf8.count ?? 0)
        }
        .max { $0.2 < $1.2 }
        .map { ($0.0, $0.1) }
    }

    private static func trimmedObject(
        _ object: [String: Any],
        key: String,
        list: [Any],
        kept: Int
    ) -> [String: Any] {
        var result = object
        result[key] = Array(list.prefix(kept))
        result["truncated"] = true
        if result["returned"] != nil {
            result["returned"] = kept
        }
        if let offset = (result["offset"] as? NSNumber)?.intValue {
            result["next_offset"] = offset + kept
            result["has_more"] = true
            result["truncation_note"] = "Only \(kept) of \(list.count) \(key) fit the MacMCP response budget. Call again with offset \(offset + kept) for the rest."
        } else {
            result["truncation_note"] = "Only \(kept) of \(list.count) \(key) fit the MacMCP response budget."
        }
        return result
    }

    static func encode(_ value: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(
                  withJSONObject: value,
                  options: [.sortedKeys, .withoutEscapingSlashes]
              )
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
