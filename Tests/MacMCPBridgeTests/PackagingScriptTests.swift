import Foundation
import XCTest
@testable import MacMCPBridge

final class PackagingScriptTests: XCTestCase {
    func testCaskCLIResolvesHomebrewSymlink() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let resources = root.appendingPathComponent("MacMCP.app/Contents/Resources", isDirectory: true)
        let macOS = root.appendingPathComponent("MacMCP.app/Contents/MacOS", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)

        let project = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let cli = resources.appendingPathComponent("macmcp")
        try FileManager.default.copyItem(
            at: project.appendingPathComponent("Packaging/macmcp"),
            to: cli
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let bridge = macOS.appendingPathComponent("macmcp-bridge")
        try Data("#!/bin/bash\nprintf 'ready\\n'\n".utf8).write(to: bridge)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bridge.path)

        let link = bin.appendingPathComponent("macmcp")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: cli)

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [link.path, "status"]
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()

        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "ready\n")

        let packagingCLI = try String(
            contentsOf: project.appendingPathComponent("Packaging/macmcp"),
            encoding: .utf8
        )
        XCTAssertTrue(packagingCLI.contains("This MacMCP app was installed from a DMG"))
    }

    func testPackagedVersionsAgree() throws {
        let app = try propertyList("Sources/MacMCPBridge/Info.plist")
        let bundle = try propertyList("Packaging/Info.plist")

        XCTAssertEqual(app["CFBundleVersion"] as? String, AppVersion.version)
        XCTAssertEqual(bundle["CFBundleShortVersionString"] as? String, AppVersion.version)
        XCTAssertEqual(bundle["CFBundleVersion"] as? String, AppVersion.version)
    }

    func testScriptsParseAndAvoidForbiddenOperations() throws {
        let scripts = try FileManager.default.contentsOfDirectory(
            at: projectURL.appendingPathComponent("scripts"),
            includingPropertiesForKeys: nil
        ) + [projectURL.appendingPathComponent("Packaging/macmcp")]
        var shellScripts: [String] = []

        for url in scripts where ["", "sh", "py"].contains(url.pathExtension) {
            // Finder and Python leave non-script entries such as .DS_Store and __pycache__.
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.hasPrefix("#!") else { continue }
            XCTAssertFalse(text.contains("tccutil reset"), "\(url.lastPathComponent) resets macOS permissions")
            XCTAssertFalse(text.contains("AuthKey_"), "\(url.lastPathComponent) names an Apple API key file")
            if text.prefix(while: { $0 != "\n" }).hasSuffix("bash") {
                shellScripts.append(url.path)
            }
        }

        XCTAssertGreaterThan(shellScripts.count, 10)
        for path in shellScripts {
            XCTAssertEqual(try runBash(["-n", path]).status, 0, "\(path) has a syntax error")
        }
    }

    func testCaskWriterDescribesTheGivenArchive() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("MacMCP-9.8.7-macos.zip")
        let cask = root.appendingPathComponent("macmcp.rb")
        try Data("abc".utf8).write(to: archive)
        let script = projectURL.appendingPathComponent("scripts/write-cask-formula.sh").path

        let result = try runBash([script, "--archive", archive.path, "--output", cask.path])

        XCTAssertEqual(result.status, 0)
        let text = try String(contentsOf: cask, encoding: .utf8)
        XCTAssertTrue(text.contains("version \"9.8.7\""))
        XCTAssertTrue(text.contains(
            "sha256 \"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\""
        ))
        XCTAssertTrue(text.contains("releases/download/v#{version}/MacMCP-#{version}-macos.zip"))
        XCTAssertTrue(text.contains("binary \"#{appdir}/MacMCP.app/Contents/Resources/macmcp\""))

        let misnamed = root.appendingPathComponent("MacMCP.zip")
        try Data("abc".utf8).write(to: misnamed)
        XCTAssertNotEqual(
            try runBash([script, "--archive", misnamed.path, "--output", cask.path]).status,
            0
        )
    }

    /// Without the patch the SDK's stdio transport polls and keeps the CPU busy.
    func testIdleStdioPatchIsAppliedToEverySwiftBuild() throws {
        for name in ["build-local-app.sh", "build-pinned-eventkit-sidecar.sh"] {
            let script = try String(
                contentsOf: projectURL.appendingPathComponent("scripts/\(name)"),
                encoding: .utf8
            )
            let patch = try XCTUnwrap(script.range(of: "patch-mcp-sdk-stdio.sh\" --package-path"), name)
            let build = try XCTUnwrap(script.range(of: "\n *swift build ", options: .regularExpression), name)
            XCTAssertLessThan(patch.lowerBound, build.lowerBound, "\(name) builds before patching the SDK")
        }
    }

    private let projectURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

    private func propertyList(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: projectURL.appendingPathComponent(path))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func runBash(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
