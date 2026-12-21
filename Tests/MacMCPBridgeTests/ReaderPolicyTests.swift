#if canImport(XCTest)
import Foundation
import MCP
import XCTest
@testable import MacMCPBridge

final class ReaderPolicyTests: XCTestCase {
    func testReaderToolSurfaceIsAnExactSnapshot() {
        XCTAssertEqual(
            ReaderPolicy.rules.map(\.publicName),
            [
                "mail.list_accounts",
                "mail.server_info",
                "mail.list_folders",
                "mail.search",
                "mail.read",
                "mail.read_attachment_text",
                "calendar.list",
                "calendar.events",
                "calendar.upcoming",
                "calendar.search",
                "reminders.list",
                "reminders.search",
                "reminders.tags"
            ]
        )
    }

    func testUnifiedToolSurfaceIncludesNarrowMailAndEventKitActions() {
        XCTAssertEqual(
            ReaderPolicy.allRules.map(\.publicName).suffix(8),
            [
                "mail.create_managed_draft",
                "mail.create_managed_reply_draft",
                "mail.update_managed_draft",
                "mail.mark",
                "calendar.create",
                "calendar.update",
                "reminders.create",
                "reminders.complete"
            ]
        )
    }

    func testCalendarSearchRequiresAtLeastOneCriterion() throws {
        let policy = ReaderPolicy()

        for arguments in [
            Optional<[String: Value]>.none,
            ["keyword": .string("  ")],
            ["keywords": .array([.string("\n")])]
        ] {
            XCTAssertThrowsError(
                try policy.prepareArguments(for: "calendar.search", supplied: arguments)
            ) { error in
                XCTAssertEqual(error as? ReaderPolicyError, .missingSearchCriteria)
            }
        }

        XCTAssertNoThrow(
            try policy.prepareArguments(
                for: "calendar.search",
                supplied: ["keyword": .string("meeting")]
            )
        )
        XCTAssertNoThrow(
            try policy.prepareArguments(
                for: "calendar.search",
                supplied: ["start_date": .string("2025-01-01")]
            )
        )
    }

    func testEventKitActionPolicyExcludesDestructiveAndAdvancedFields() {
        let rules = Dictionary(
            uniqueKeysWithValues: ReaderPolicy.eventKitActionRules.map { ($0.publicName, $0) }
        )

        XCTAssertEqual(rules["calendar.create"]?.allowedArguments, [
            "title", "start_time", "end_time", "notes", "location", "url",
            "calendar_name", "calendar_source", "all_day", "timezone", "alarms", "recurrence"
        ])
        XCTAssertEqual(rules["calendar.update"]?.allowedArguments, [
            "event_id", "title", "start_time", "end_time", "notes", "location",
            "all_day", "timezone", "clear_timezone", "alarms", "recurrence", "clear_recurrence"
        ])
        XCTAssertEqual(rules["reminders.create"]?.allowedArguments, [
            "title", "notes", "due_date", "priority", "calendar_name", "calendar_source",
            "recurrence", "location_trigger"
        ])
        XCTAssertEqual(rules["reminders.complete"]?.allowedArguments, ["reminder_id"])
        XCTAssertEqual(rules["reminders.complete"]?.defaultArguments, ["completed": .bool(true)])
        XCTAssertFalse(rules.values.contains { $0.allowedArguments.contains("structured_location") })
    }

    func testMailReadForcesNonMutatingArguments() throws {
        let arguments = try ReaderPolicy().prepareArguments(
            for: "mail.read",
            supplied: ["message_id": .string("opaque")]
        )

        XCTAssertEqual(arguments["mark_as_read"], .bool(false))
        XCTAssertEqual(arguments["include_html"], .bool(false))
        XCTAssertEqual(arguments["include_headers"], .bool(false))
        XCTAssertEqual(arguments["max_body_chars"], .int(12_000))
    }

    func testMailReadRejectsMarkAsReadEvenWhenFalse() {
        XCTAssertThrowsError(
            try ReaderPolicy().prepareArguments(
                for: "mail.read",
                supplied: ["mark_as_read": .bool(false)]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .unknownArgument("mark_as_read"))
        }
    }

    func testAttachmentReaderRejectsSidecarOutputDirectory() {
        XCTAssertThrowsError(
            try ReaderPolicy().prepareArguments(
                for: "mail.read_attachment_text",
                supplied: ["output_dir": .string("/tmp")]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .unknownArgument("output_dir"))
        }
    }

    func testSearchLimitIsClamped() throws {
        let arguments = try ReaderPolicy().prepareArguments(
            for: "mail.search",
            supplied: ["limit": .int(10_000)]
        )
        XCTAssertEqual(arguments["limit"], .int(25))
    }

    func testReminderListUsesACompactDefault() throws {
        let arguments = try ReaderPolicy().prepareArguments(
            for: "reminders.list",
            supplied: nil
        )
        XCTAssertEqual(arguments["limit"], .int(10))
    }

    func testCalendarDetailDefaultsToSummaryButAllowsStandardAndFields() throws {
        let selectedFields: [Value] = [
            .string("title"), .string("notes"), .string("location"),
            .string("url"), .string("structured_location"), .string("attendees"),
            .string("organizer")
        ]
        let policy = ReaderPolicy()

        for toolName in ["calendar.events", "calendar.upcoming", "calendar.search"] {
            let searchCriterion: [String: Value] = toolName == "calendar.search"
                ? ["keyword": .string("meeting")]
                : [:]
            let arguments = try policy.prepareArguments(
                for: toolName,
                supplied: searchCriterion.merging(["limit": .int(5)]) { _, new in new }
            )
            XCTAssertEqual(arguments["detail_level"], .string("summary"), toolName)

            let detailed = try policy.prepareArguments(
                for: toolName,
                supplied: searchCriterion.merging(["detail_level": .string("standard")]) { _, new in new }
            )
            XCTAssertEqual(detailed["detail_level"], .string("standard"), toolName)

            let selected = try policy.prepareArguments(
                for: toolName,
                supplied: searchCriterion.merging(["fields": .array(selectedFields)]) { _, new in new }
            )
            XCTAssertEqual(selected["fields"], .array(selectedFields), toolName)
        }
    }

    func testUpcomingCalendarRangeUsesBoundedShortcutsAndNormalizesCommonAliases() throws {
        let policy = ReaderPolicy()

        let normalized = try policy.prepareArguments(
            for: "calendar.upcoming",
            supplied: ["range": .string("7d")]
        )
        XCTAssertEqual(normalized["range"], .string("next_7_days"))

        let thirtyDays = try policy.prepareArguments(
            for: "calendar.upcoming",
            supplied: ["range": .string("30d")]
        )
        XCTAssertEqual(thirtyDays["range"], .string("next_30_days"))

        XCTAssertThrowsError(
            try policy.prepareArguments(
                for: "calendar.upcoming",
                supplied: ["range": .string("6d")]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .invalidArgument("range"))
        }
    }

    func testUpcomingCalendarSchemaPublishesSupportedRangeShortcuts() throws {
        let upstream = Tool(
            name: "list_events_quick",
            description: "Quick calendar ranges",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "range": .object(["type": .string("string")]),
                    "week_starts_on": .object(["type": .string("string")]),
                    "limit": .object(["type": .string("integer")]),
                    "detail_level": .object(["type": .string("string")]),
                    "fields": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")])
                    ])
                ])
            ])
        )

        let policy = ReaderPolicy()
        let projected = try policy.project(upstream: upstream, using: policy.rule(for: "calendar.upcoming"))
        let range = projected.inputSchema.objectValue?["properties"]?.objectValue?["range"]?.objectValue

        XCTAssertEqual(
            range?["enum"],
            .array([
                .string("next_30_days"), .string("next_7_days"), .string("next_week"),
                .string("this_month"), .string("this_week"), .string("today"), .string("tomorrow")
            ])
        )

        let properties = projected.inputSchema.objectValue?["properties"]?.objectValue
        XCTAssertEqual(
            properties?["detail_level"]?.objectValue?["enum"],
            .array([.string("standard"), .string("summary")])
        )
        XCTAssertEqual(properties?["fields"]?.objectValue?["type"], .string("array"))
        XCTAssertEqual(
            properties?["fields"]?.objectValue?["items"],
            .object(["type": .string("string")])
        )
    }

    func testUnknownToolsAndArgumentsFailClosed() {
        XCTAssertThrowsError(
            try ReaderPolicy().prepareArguments(for: "mail.delete", supplied: nil)
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .unavailableTool)
        }

        XCTAssertThrowsError(
            try ReaderPolicy().prepareArguments(
                for: "mail.search",
                supplied: ["surprise": .string("value")]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .unknownArgument("surprise"))
        }
    }

    func testMailActionPolicyAllowsOnlyDeclaredFlagActions() throws {
        let policy = ReaderPolicy(rules: ReaderPolicy.mailActionRules)
        XCTAssertEqual(policy.publicToolNames, [
            "mail.create_managed_draft", "mail.create_managed_reply_draft",
            "mail.update_managed_draft", "mail.mark"
        ])
        XCTAssertEqual(
            try policy.prepareArguments(
                for: "mail.mark",
                supplied: ["message_id": .string("opaque"), "action": .string("flagged")]
            )["action"],
            .string("flagged")
        )
        XCTAssertThrowsError(
            try policy.prepareArguments(
                for: "mail.mark",
                supplied: ["message_id": .string("opaque"), "action": .string("answered")]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .invalidArgument("action"))
        }
        let draftArguments = try policy.prepareArguments(
            for: "mail.create_managed_draft",
            supplied: [
                "to": .array([.string("person@example.com")]),
                "cc": .array([.string("copy@example.com")]),
                "bcc": .array([.string("blind@example.com")])
            ]
        )
        XCTAssertEqual(draftArguments["to"], .array([.string("person@example.com")]))
        XCTAssertEqual(draftArguments["cc"], .array([.string("copy@example.com")]))
        XCTAssertEqual(draftArguments["bcc"], .array([.string("blind@example.com")]))

        let replyArguments = try policy.prepareArguments(
            for: "mail.create_managed_reply_draft",
            supplied: [
                "message_id": .string("opaque"),
                "to": .array([.string("sender@example.com")]),
                "reply_all": .bool(false),
                "quote_original": .bool(true),
                "body_text": .string("Reply body")
            ]
        )
        XCTAssertEqual(replyArguments["message_id"], .string("opaque"))
        XCTAssertEqual(replyArguments["to"], .array([.string("sender@example.com")]))
        XCTAssertThrowsError(
            try policy.prepareArguments(
                for: "mail.create_managed_reply_draft",
                supplied: ["message_id": .string("opaque"), "in_reply_to": .string("forged")]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .unknownArgument("in_reply_to"))
        }
    }

    func testMailActionProjectionMarksMutatingToolAndNarrowedEnum() throws {
        let upstream = Tool(
            name: "mark_email",
            description: "Change any message flag",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "message_id": .object(["type": .string("string")]),
                    "action": .object(["type": .string("string")])
                ]),
                "required": .array([.string("message_id"), .string("action")])
            ])
        )
        let policy = ReaderPolicy(rules: ReaderPolicy.mailActionRules)
        let projected = try policy.project(upstream: upstream, using: policy.rule(for: "mail.mark"))

        XCTAssertEqual(projected.annotations.readOnlyHint, false)
        XCTAssertEqual(projected.annotations.idempotentHint, true)
        XCTAssertEqual(
            projected.inputSchema.objectValue?["properties"]?.objectValue?["action"]?.objectValue?["enum"],
            .array([.string("flagged"), .string("read"), .string("unflagged"), .string("unread")])
        )
    }

    func testProjectedSchemaRemovesMutationFields() throws {
        let upstream = Tool(
            name: "read_email",
            description: "Read email",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "message_id": .object(["type": .string("string")]),
                    "mark_as_read": .object(["type": .string("boolean")]),
                    "include_html": .object(["type": .string("boolean")]),
                    "include_headers": .object(["type": .string("boolean")]),
                    "max_body_chars": .object(["type": .string("integer")])
                ]),
                "required": .array([.string("message_id")])
            ])
        )
        let policy = ReaderPolicy()
        let rule = try policy.rule(for: "mail.read")
        let projected = try policy.project(upstream: upstream, using: rule)
        let root = projected.inputSchema.objectValue
        let properties = root?["properties"]?.objectValue

        XCTAssertNotNil(properties?["message_id"])
        XCTAssertNotNil(properties?["max_body_chars"])
        XCTAssertNil(properties?["mark_as_read"])
        XCTAssertNil(properties?["include_html"])
        XCTAssertNil(properties?["include_headers"])
        XCTAssertEqual(root?["additionalProperties"], .bool(false))
        XCTAssertEqual(projected.annotations.readOnlyHint, true)
        XCTAssertEqual(projected.outputSchema, ReaderOutputSchema.untrustedData)
        XCTAssertFalse(projected.description?.contains("Read email") ?? true)
        XCTAssertTrue(projected.description?.contains("local macOS Mail") == true)
        XCTAssertTrue(projected.description?.contains("mail.search") == true)
    }

    func testProjectedDescriptionsRouteNaturalLanguageDomains() throws {
        let cases = [
            ("mail.search", "new, recent, unread"),
            ("calendar.upcoming", "calendar today"),
            ("reminders.list", "local Apple Reminders")
        ]

        for (name, expectedPhrase) in cases {
            XCTAssertTrue(
                MacMCPServerMetadata.toolDescription(for: name, exposure: .reader).contains(expectedPhrase),
                "Expected \(name) description to contain \(expectedPhrase)"
            )
        }
    }

    func testManagedReplyDraftDescriptionRequiresApprovalAndExplainsThreading() {
        let description = MacMCPServerMetadata.toolDescription(
            for: "mail.create_managed_reply_draft",
            exposure: .mailAction
        )
        XCTAssertTrue(description.contains("In-Reply-To"))
        XCTAssertTrue(description.contains("explicitly asks"))
        XCTAssertTrue(description.contains("cannot send email"))
        XCTAssertTrue(MacMCPServerMetadata.instructions.contains("wait for the user's approval"))
    }

    func testZeroArgumentToolAcceptsObjectSchemaWithoutProperties() throws {
        let upstream = Tool(
            name: "list_accounts",
            description: "List accounts",
            inputSchema: .object(["type": .string("object")])
        )
        let policy = ReaderPolicy()
        let rule = try policy.rule(for: "mail.list_accounts")
        let projected = try policy.project(upstream: upstream, using: rule)

        XCTAssertEqual(projected.inputSchema.objectValue?["properties"], .object([:]))
        XCTAssertEqual(projected.inputSchema.objectValue?["additionalProperties"], .bool(false))
    }

    func testBinaryDataArgumentsAreRejected() {
        XCTAssertThrowsError(
            try ReaderPolicy().prepareArguments(
                for: "mail.search",
                supplied: ["subject": .data(Data([0x00]))]
            )
        ) { error in
            XCTAssertEqual(error as? ReaderPolicyError, .invalidArgument("subject"))
        }
    }

    func testMissingSafetyInterlockFailsClosed() throws {
        let upstream = Tool(
            name: "read_email",
            description: "Changed upstream",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "message_id": .object(["type": .string("string")])
                ])
            ])
        )
        let policy = ReaderPolicy()
        let rule = try policy.rule(for: "mail.read")

        XCTAssertThrowsError(try policy.project(upstream: upstream, using: rule)) { error in
            XCTAssertEqual(
                error as? ReaderPolicyError,
                .incompatibleUpstreamSchema("read_email")
            )
        }
    }
}
#endif
