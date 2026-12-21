import Foundation
import MCP
import Testing
@testable import MacMCPBridge

/// Regression: when not even one list item fit the budget, the compactor
/// returned an empty page with `has_more: true` and `next_offset == offset`,
/// so a client following the paging fields retried the same offset forever.
struct JSONResponseCompactorPagingTests {
    @Test func pageWhereNoItemFitsNeverPointsBackToTheSameOffset() throws {
        let result = try compactOversizedPage(offset: 40)
        let page = try #require(
            try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
            "result must stay a valid JSON object"
        )

        #expect(page["truncated"] as? Bool == true)
        if page["has_more"] as? Bool == true {
            let next = try #require(page["next_offset"] as? Int)
            #expect(next > 40, "next_offset must advance past the requested offset")
        }
        if let messages = page["messages"] as? [Any] {
            #expect(!messages.isEmpty, "an empty page with paging fields loops the caller")
        }
    }

    @Test func pageKeepsAtLeastOneItemWhenOneFits() throws {
        let budget = 1_600
        let result = try compactOversizedPage(offset: 0, budget: budget)
        #expect(result.utf8.count <= budget)
        let page = try #require(
            try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any]
        )
        let messages = try #require(page["messages"] as? [Any])
        #expect(messages.count == 1)
        #expect(page["next_offset"] as? Int == 1)
        #expect(page["has_more"] as? Bool == true)
    }

    @Test func cursorAtThePolicyMaximumIsKeptAndAdvances() throws {
        let page = try trimmedPage(offset: 9_999, budget: 1_600, expectedCount: 1)

        #expect(page["has_more"] as? Bool == true)
        let next = try #require(page["next_offset"] as? Int)
        #expect(next == 10_000)
        #expect(try effectiveOffset(requesting: next) == next, "ReaderPolicy must not clamp an offered cursor")
    }

    /// `ReaderPolicy` clamps larger offsets to 10 000, so a cursor above it
    /// would send the caller back to messages it has already received. The
    /// source page carries its own `next_offset`, which must be removed too.
    @Test(arguments: [
        (offset: 9_999, budget: 2_700, kept: 2),
        (offset: 10_000, budget: 1_600, kept: 1)
    ])
    func cursorAboveThePolicyMaximumIsRemoved(offset: Int, budget: Int, kept: Int) throws {
        let unreachable = offset + kept
        #expect(try effectiveOffset(requesting: unreachable) < unreachable)

        let page = try trimmedPage(offset: offset, budget: budget, expectedCount: kept)

        #expect(page["next_offset"] == nil)
        #expect(page["has_more"] == nil)
        let note = try #require(page["truncation_note"] as? String)
        #expect(!note.contains("\(unreachable)"), "the note must not suggest an unreachable offset")
    }

    @Test func trimmingAnotherListLeavesMessagesAndPagingUnchanged() throws {
        let messages: [[String: Any]] = (0..<3).map { ["message_id": "handle-\($0)", "seen": true] }
        let extra = (0..<30).map { "\($0)-" + String(repeating: "x", count: 60) }
        let budget = 1_200
        let result = try compact([
            "summary": "3 of 90 messages",
            "returned": 3,
            "offset": 40,
            "next_offset": 43,
            "has_more": true,
            "messages": messages,
            "extra": extra
        ], budget: budget)
        #expect(result.utf8.count <= budget)
        let page = try decode(result)

        let keptExtra = try #require(page["extra"] as? [String])
        #expect(!keptExtra.isEmpty)
        #expect(keptExtra.count < extra.count)
        #expect(page["truncated"] as? Bool == true)

        let keptMessages = try #require(page["messages"] as? [[String: Any]])
        #expect(keptMessages as NSArray == messages as NSArray)
        #expect(page["summary"] as? String == "3 of 90 messages")
        #expect(page["returned"] as? Int == 3)
        #expect(page["offset"] as? Int == 40)
        #expect(page["next_offset"] as? Int == 43)
        #expect(page["has_more"] as? Bool == true)
    }

    // MARK: - Helpers

    private func trimmedPage(offset: Int, budget: Int, expectedCount: Int) throws -> [String: Any] {
        let result = try compactOversizedPage(offset: offset, budget: budget)
        #expect(result.utf8.count <= budget)
        let page = try decode(result)
        let messages = try #require(page["messages"] as? [Any])
        #expect(messages.count == expectedCount)
        #expect(page["returned"] as? Int == expectedCount)
        #expect(page["offset"] as? Int == offset)
        #expect(page["truncated"] as? Bool == true)
        #expect(page["summary"] == nil, "the source summary counts messages that were dropped")
        return page
    }

    /// The offset the mail sidecar would receive if a caller asked for `offset`.
    private func effectiveOffset(requesting offset: Int) throws -> Int {
        let arguments = try ReaderPolicy().prepareArguments(
            for: "mail.search",
            supplied: ["offset": .int(offset)]
        )
        return try #require(arguments["offset"]?.intValue)
    }

    private func decode(_ json: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    private func compact(_ object: [String: Any], budget: Int) throws -> String {
        let source = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        return try #require(
            JSONResponseCompactor().compact(source, publicToolName: "mail.search") { $0.utf8.count <= budget }
        )
    }

    /// Each message carries a 1 000-character protected handle, which the
    /// compactor never shortens, so the default 600-byte budget fits no item.
    private func compactOversizedPage(offset: Int, budget: Int = 600) throws -> String {
        let messages: [[String: Any]] = (0..<3).map { index in
            ["message_id": String(repeating: "\(index)", count: 1_000), "seen": true]
        }
        return try compact([
            "summary": "3 of 90 messages",
            "returned": 3,
            "offset": offset,
            "next_offset": offset + 3,
            "has_more": true,
            "messages": messages
        ], budget: budget)
    }
}
