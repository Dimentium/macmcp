import Foundation
import MCP
import Testing
@testable import MacMCPBridge

/// Regression: a 25-message `mail.search` page was cut at a byte boundary to
/// fit the response budget, so ChatGPT received invalid JSON inside the
/// untrusted-data envelope.
///
/// Written with Swift Testing so it also runs where only the Command Line
/// Tools (no XCTest) are installed.
struct MailSearchResponseJSONTests {
    @Test func twentyFiveMessageSearchPageStaysValidCompleteJSON() throws {
        let source = mailSearchOutput(count: 25)
        let result = UntrustedContentFilter().filter(
            CallTool.Result(content: [.text(source)]),
            publicToolName: "mail.search",
            markerID: "fixed"
        )

        #expect(result.isError == false)
        #expect(try JSONEncoder().encode(Value(result)).count <= UntrustedContentFilter().maximumResponseBytes)
        let page = try payload(of: result)
        let messages = try #require(page["messages"] as? [[String: Any]])
        #expect(messages.count == 25)
        #expect(page["truncated"] == nil)
        for (index, message) in messages.enumerated() {
            let handle = try #require(message["message_id"] as? String)
            #expect(handle == messageID(uid: 1_000 - index), "handles must survive for mail.read")
            #expect(throws: Never.self) { try MessageHandle(opaqueValue: handle) }
            #expect(message["subject"] != nil)
            #expect(message["from"] != nil)
            #expect(message["seen"] != nil)
        }
    }

    @Test func oversizedSearchPageIsTrimmedToValidJSONWithContinuationOffset() throws {
        let source = mailSearchOutput(count: 25, offset: 50)
        let filter = UntrustedContentFilter(maximumResponseBytes: 4_000)
        let result = filter.filter(
            CallTool.Result(content: [.text(source)]),
            publicToolName: "mail.search",
            markerID: "fixed"
        )

        #expect(try JSONEncoder().encode(Value(result)).count <= 4_000)
        let page = try payload(of: result)
        let messages = try #require(page["messages"] as? [[String: Any]])
        #expect(messages.count > 0)
        #expect(messages.count < 25)
        #expect(page["returned"] as? Int == messages.count)
        #expect(page["has_more"] as? Bool == true)
        #expect(page["next_offset"] as? Int == 50 + messages.count)
        #expect(page["truncated"] as? Bool == true)
        #expect(messages.first?["message_id"] as? String == messageID(uid: 1_000))
    }

    @Test func longMailReadBodyIsShortenedAsValidJSON() throws {
        let body = String(repeating: "Важное письмо: \"проверьте\" отчёт.\n", count: 400)
        let source = try jsonString([
            "summary": "Read message",
            "message_id": messageID(uid: 42),
            "mailbox": "INBOX",
            "account_id": "icloud",
            "subject": "Отчёт",
            "body_text": body
        ])
        let result = UntrustedContentFilter().filter(
            CallTool.Result(content: [.text(source)]),
            publicToolName: "mail.read",
            markerID: "fixed"
        )

        #expect(try JSONEncoder().encode(Value(result)).count <= UntrustedContentFilter().maximumResponseBytes)
        let message = try payload(of: result)
        #expect(message["message_id"] as? String == messageID(uid: 42))
        let text = try #require(message["body_text"] as? String)
        #expect(text.hasPrefix("Важное письмо"))
        #expect(text.hasSuffix("…[truncated]"))
    }

    @Test func plainTextStillUsesByteBound() {
        let result = UntrustedContentFilter(maximumResponseBytes: 2_000).filter(
            CallTool.Result(content: [.text(String(repeating: "plain ", count: 2_000))]),
            publicToolName: "reminders.list",
            markerID: "fixed"
        )
        #expect(text(from: result).contains("[truncated]"))
    }

    // MARK: - Fixtures

    private func messageID(uid: Int) -> String {
        // Same shape as mail-mcp's msgid.Encode("icloud", "INBOX", ...).
        "aWNsb3Vk.SU5CT1g.1712345678.\(uid)"
    }

    /// Mirrors mail-mcp `searchOutput`, serialized like Go `json.Marshal`
    /// (compact, `<`/`>` escaped as `\u003c`/`\u003e`). Subjects are realistic
    /// non-ASCII text, which costs two UTF-8 bytes per character.
    private func mailSearchOutput(count: Int, offset: Int = 0) -> String {
        let messages = (0..<count).map { index -> String in
            let uid = 1_000 - index
            return """
            {"message_id":"\(messageID(uid: uid))","mailbox":"INBOX","from":"Служба поддержки \\u003csupport-\(index)@notifications.example.com\\u003e","to":["owner@example.invalid"],"subject":"Счёт №\(index) за декабрь: требуется подтверждение оплаты до пятницы","date":"2026-12-20T10:\(String(format: "%02d", index)):00Z","flags":["\\\\Seen"],"seen":\(index % 3 != 0),"flagged":false,"answered":false,"size_bytes":\(48_000 + index),"has_attachments":\(index % 4 == 0)}
            """
        }
        return """
        {"summary":"\(count) of 120 messages in INBOX","folder":"INBOX","total_matches":120,"returned":\(count),"offset":\(offset),"next_offset":\(offset + count),"has_more":true,"messages":[\(messages.joined(separator: ","))]}
        """
    }

    private func jsonString(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func payload(of result: CallTool.Result) throws -> [String: Any] {
        let envelope = text(from: result)
        #expect(result.structuredContent?.objectValue?["untrusted_data"] == .string(envelope))
        var lines = envelope.components(separatedBy: "\n")
        #expect(lines.first?.hasPrefix("BEGIN_UNTRUSTED_DATA") == true)
        #expect(lines.last?.hasPrefix("END_UNTRUSTED_DATA") == true)
        lines.removeFirst(2)
        lines.removeLast()
        let data = Data(lines.joined(separator: "\n").utf8)
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any], "payload must be a valid JSON object")
    }

    private func text(from result: CallTool.Result) -> String {
        guard let first = result.content.first,
              case .text(let text, _, _) = first
        else { return "" }
        return text
    }
}
