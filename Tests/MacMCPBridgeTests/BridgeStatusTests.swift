import XCTest
import MCP
@testable import MacMCPBridge

private actor BridgeToolClient: SidecarToolClient {
    private let advertisedTools: [Tool]

    init(advertisedTools: [Tool]) {
        self.advertisedTools = advertisedTools
    }

    func connect() async throws {}
    func listTools(cursor: String?) async throws -> (tools: [Tool], nextCursor: String?) {
        (advertisedTools, nil)
    }
    func callTool(name: String, arguments: [String: Value]?) async throws -> CallTool.Result {
        CallTool.Result(content: [.text(text: "ok", annotations: nil, _meta: nil)])
    }
    func disconnect() async {}
}

final class BridgeStatusTests: XCTestCase {
    func testServerRespectsTheExplicitPublishedPolicy() async throws {
        let inputSchema: Value = .object(["type": .string("object")])
        let readerRule = ReaderToolRule(
            publicName: "mail.reader",
            sidecarID: "mail",
            upstreamName: "reader_tool"
        )
        let actionRule = ReaderToolRule(
            publicName: "mail.action",
            sidecarID: "mail",
            upstreamName: "action_tool",
            exposure: .mailAction
        )
        let router = GatewayRouter()
        try await router.attach(
            sidecarID: "mail",
            client: BridgeToolClient(advertisedTools: [
                Tool(name: "reader_tool", description: "", inputSchema: inputSchema),
                Tool(name: "action_tool", description: "", inputSchema: inputSchema)
            ]),
            policy: ReaderPolicy(rules: [readerRule, actionRule])
        )

        let tools = await BridgeServer.exposedTools(
            router: router,
            policy: ReaderPolicy(rules: [readerRule])
        )

        XCTAssertEqual(tools.map(\.name), ["bridge_status", "mail.reader"])
    }

    func testInitialStatusIsReaderOnly() throws {
        let status = BridgeStatus.initial

        XCTAssertEqual(status.mode, .reader)
        XCTAssertFalse(status.writeCapabilitiesEnabled)

        let json = try status.encodedJSON()
        XCTAssertTrue(json.contains("\"mode\":\"reader\""))
        XCTAssertTrue(json.contains("\"writeCapabilitiesEnabled\":false"))
    }

    func testHandshakeAloneLeavesEventKitConnectedUnverified() throws {
        let status = BridgeStatus.connected(mail: true, eventKit: true)

        XCTAssertEqual(status.mail, .connectedUnverified)
        XCTAssertEqual(status.calendar, .connectedUnverified)
        XCTAssertEqual(status.reminders, .connectedUnverified)

        let json = try status.encodedJSON()
        XCTAssertTrue(json.contains("\"calendar\":\"connected_unverified\""))
        XCTAssertTrue(json.contains("\"reminders\":\"connected_unverified\""))
        XCTAssertFalse(json.contains("\"calendar\":\"ready\""))
        XCTAssertFalse(json.contains("\"reminders\":\"ready\""))
    }

    func testCalendarAndRemindersUpdateIndependently() async {
        let source = BridgeStatusSource(status: .connected(mail: false, eventKit: true))

        await source.updateCalendar(.ready)
        var status = await source.snapshot()
        XCTAssertEqual(status.calendar, .ready)
        XCTAssertEqual(status.reminders, .connectedUnverified)

        await source.updateReminders(.unavailable)
        status = await source.snapshot()
        XCTAssertEqual(status.calendar, .ready)
        XCTAssertEqual(status.reminders, .unavailable)
    }

    func testBridgeStatusReadsUpdatedSnapshot() async throws {
        let source = BridgeStatusSource(status: .connected(mail: false, eventKit: true))
        let server = await BridgeServer(statusSource: source)
        var result = await server.bridgeStatusResult(arguments: nil)
        XCTAssertTrue(text(from: result).contains("\"calendar\":\"connected_unverified\""))
        XCTAssertEqual(
            result.structuredContent?.objectValue?["calendar"],
            .string("connected_unverified")
        )

        await source.updateCalendar(.ready)
        result = await server.bridgeStatusResult(arguments: nil)
        XCTAssertTrue(text(from: result).contains("\"calendar\":\"ready\""))
    }

    private func text(from result: CallTool.Result) -> String {
        guard let first = result.content.first,
              case .text(let text, _, _) = first
        else { return "" }
        return text
    }
}
