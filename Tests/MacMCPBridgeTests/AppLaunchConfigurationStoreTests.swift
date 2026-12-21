#if canImport(XCTest)
import Foundation
import XCTest
@testable import MacMCPBridge

final class AppLaunchConfigurationStoreTests: XCTestCase {
    func testReadsStoredLaunchArguments() throws {
        let fileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "launchAtLogin": true,
          "args": [
            "--mail-sidecar",
            "/Users/example/.local/opt/macmcp/libexec/mail-mcp",
            "--gmail-address",
            "reader@gmail.com"
          ]
        }
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        let args = try AppLaunchConfigurationStore(fileURL: fileURL).readArguments()
        let configuration = try AppLaunchConfigurationStore(fileURL: fileURL).readConfiguration()

        XCTAssertEqual(args, [
            "--mail-sidecar",
            "/Users/example/.local/opt/macmcp/libexec/mail-mcp",
            "--gmail-address",
            "reader@gmail.com"
        ])
        XCTAssertEqual(configuration?.launchAtLogin, true)
    }

    func testMissingLaunchConfigReturnsNil() throws {
        let fileURL = try temporaryFileURL()

        XCTAssertNil(try AppLaunchConfigurationStore(fileURL: fileURL).readArguments())
    }

    func testMigratesLegacyLaunchConfigAndState() throws {
        let fileURL = try temporaryFileURL()
        let legacyFileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "launchAtLogin": true,
          "args": [
            "--mail-sidecar",
            "/Users/example/.local/opt/mac-agent-bridge/libexec/mail-mcp",
            "--gmail-address",
            "reader@gmail.com",
            "--eventkit-sidecar",
            "/Users/example/.local/opt/mac-agent-bridge/libexec/CheICalMCP"
          ]
        }
        """.write(to: legacyFileURL, atomically: true, encoding: .utf8)
        let legacyStateURL = legacyFileURL
            .deletingLastPathComponent()
            .appendingPathComponent("mail-action-access.json")
        try "{\"schemaVersion\":1}".write(
            to: legacyStateURL,
            atomically: true,
            encoding: .utf8
        )

        let store = AppLaunchConfigurationStore(
            fileURL: fileURL,
            legacyFileURL: legacyFileURL
        )
        let configuration = try store.readConfiguration()

        XCTAssertEqual(configuration?.args, ["--gmail-address", "reader@gmail.com"])
        XCTAssertEqual(configuration?.launchAtLogin, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("mail-action-access.json").path))
    }

    func testPreservesCustomSidecarPathWhenMigratingLegacyLaunchConfig() throws {
        let fileURL = try temporaryFileURL()
        let legacyFileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "args": [
            "--mail-sidecar",
            "/opt/custom/mail-mcp",
            "--gmail-address",
            "reader@gmail.com"
          ]
        }
        """.write(to: legacyFileURL, atomically: true, encoding: .utf8)

        let configuration = try AppLaunchConfigurationStore(
            fileURL: fileURL,
            legacyFileURL: legacyFileURL
        ).readConfiguration()

        XCTAssertEqual(configuration?.args, [
            "--mail-sidecar",
            "/opt/custom/mail-mcp",
            "--gmail-address",
            "reader@gmail.com"
        ])
    }

    func testRejectsPasswordCommandInLaunchConfig() throws {
        let fileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "args": ["--store-mail-password", "reader@gmail.com"]
        }
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(
            try AppLaunchConfigurationStore(fileURL: fileURL).readArguments()
        ) { error in
            XCTAssertEqual(
                error as? AppLaunchConfigurationError,
                .passwordCommandNotAllowed
            )
        }
    }

    func testRejectsStdioProxyInLaunchConfig() throws {
        let fileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "args": ["--stdio-proxy", "/tmp/mcp.sock"]
        }
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(
            try AppLaunchConfigurationStore(fileURL: fileURL).readArguments()
        ) { error in
            XCTAssertEqual(
                error as? AppLaunchConfigurationError,
                .passwordCommandNotAllowed
            )
        }
    }

    func testRejectsControlCharactersInLaunchConfig() throws {
        let fileURL = try temporaryFileURL()
        let data = Data("""
        {
          "schemaVersion": 1,
          "args": ["--gmail-address", "reader\\u0001@gmail.com"]
        }
        """.utf8)
        try data.write(to: fileURL)

        XCTAssertThrowsError(
            try AppLaunchConfigurationStore(fileURL: fileURL).readArguments()
        ) { error in
            XCTAssertEqual(error as? AppLaunchConfigurationError, .invalidArgument)
        }
    }

    func testReadsValidatedChatGPTTunnelConfiguration() throws {
        let fileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "args": [],
          "chatGPTTunnel": {
            "tunnelID": "tunnel_0123456789abcdef0123456789abcdef",
            "clientPath": "/opt/homebrew/bin/tunnel-client",
            "profile": "macmcp-local"
          }
        }
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        let configuration = try AppLaunchConfigurationStore(fileURL: fileURL).readConfiguration()

        XCTAssertEqual(
            configuration?.chatGPTTunnel,
            ChatGPTTunnelConfiguration(
                tunnelID: "tunnel_0123456789abcdef0123456789abcdef",
                clientPath: "/opt/homebrew/bin/tunnel-client",
                profile: "macmcp-local"
            )
        )
    }

    func testWritesPrivateValidatedConfiguration() throws {
        let fileURL = try temporaryFileURL()
        let store = AppLaunchConfigurationStore(fileURL: fileURL)
        let tunnel = ChatGPTTunnelConfiguration(
            tunnelID: "tunnel_0123456789abcdef0123456789abcdef",
            clientPath: "/opt/homebrew/bin/tunnel-client",
            profile: "macmcp-local"
        )

        try store.write(
            arguments: ["--gmail-address", "reader@gmail.com"],
            launchAtLogin: true,
            chatGPTTunnel: tunnel
        )

        XCTAssertEqual(
            try store.readConfiguration(),
            AppLaunchConfigurationStore.Configuration(
                args: ["--gmail-address", "reader@gmail.com"],
                launchAtLogin: true,
                chatGPTTunnel: tunnel
            )
        )
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        XCTAssertEqual(attributes[.posixPermissions] as? NSNumber, 0o600)
    }

    func testWriteRejectsPasswordCommands() throws {
        let store = AppLaunchConfigurationStore(fileURL: try temporaryFileURL())

        XCTAssertThrowsError(
            try store.write(
                arguments: ["--store-mail-password", "reader@gmail.com"],
                launchAtLogin: true
            )
        ) { error in
            XCTAssertEqual(
                error as? AppLaunchConfigurationError,
                .passwordCommandNotAllowed
            )
        }
    }

    func testRejectsUnsafeChatGPTTunnelConfiguration() throws {
        let fileURL = try temporaryFileURL()
        try """
        {
          "schemaVersion": 1,
          "args": [],
          "chatGPTTunnel": {
            "tunnelID": "not-a-tunnel",
            "clientPath": "/tmp/other-command",
            "profile": "bad profile"
          }
        }
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(
            try AppLaunchConfigurationStore(fileURL: fileURL).readConfiguration()
        ) { error in
            XCTAssertEqual(
                error as? AppLaunchConfigurationError,
                .invalidChatGPTTunnelConfiguration
            )
        }
    }

    private func temporaryFileURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory.appendingPathComponent("launch.json")
    }
}
#endif
