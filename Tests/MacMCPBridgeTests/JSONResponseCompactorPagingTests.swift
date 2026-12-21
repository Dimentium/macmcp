import Foundation
import XCTest
@testable import MacMCPBridge

/// Regression: when not even one list item fit the budget, the compactor
/// returned an empty page with `has_more: true` and `next_offset == offset`,
/// so a client following the paging fields retried the same offset forever.
final class JSONResponseCompactorPagingTests: XCTestCase {
    func testPageWhereNoItemFitsNeverPointsBackToTheSameOffset() throws {
        let result = try compactOversizedPage(offset: 40)
        let page = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
            "result must stay a valid JSON object"
        )

        XCTAssertEqual(page["truncated"] as? Bool, true)
        if page["has_more"] as? Bool == true {
            let next = try XCTUnwrap(page["next_offset"] as? Int)
            XCTAssertGreaterThan(next, 40, "next_offset must advance past the requested offset")
        }
        if let messages = page["messages"] as? [Any] {
            XCTAssertFalse(messages.isEmpty, "an empty page with paging fields loops the caller")
        }
    }

    func testPageKeepsAtLeastOneItemWhenOneFits() throws {
        let budget = 1_600
        let result = try compactOversizedPage(offset: 0, budget: budget)
        XCTAssertLessThanOrEqual(result.utf8.count, budget)
        let page = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any]
        )
        let messages = try XCTUnwrap(page["messages"] as? [Any])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(page["next_offset"] as? Int, 1)
        XCTAssertEqual(page["has_more"] as? Bool, true)
    }

    /// Each message carries a 1 000-character protected handle, which the
    /// compactor never shortens, so the default 600-byte budget fits no item.
    private func compactOversizedPage(offset: Int, budget: Int = 600) throws -> String {
        let messages: [[String: Any]] = (0..<3).map { index in
            ["message_id": String(repeating: "\(index)", count: 1_000), "seen": true]
        }
        let object: [String: Any] = [
            "summary": "3 of 90 messages",
            "returned": 3,
            "offset": offset,
            "next_offset": offset + 3,
            "has_more": true,
            "messages": messages
        ]
        let source = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        return try XCTUnwrap(
            JSONResponseCompactor().compact(source, publicToolName: "mail.search") { $0.utf8.count <= budget }
        )
    }
}
