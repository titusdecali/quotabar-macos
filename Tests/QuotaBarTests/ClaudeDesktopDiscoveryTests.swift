import Foundation
import Testing
@testable import QuotaBar

@Test func discoversDesktopSlotsAndVersionedClaudeCodeWithoutPATH() throws {
    let files = FileManager.default
    let home = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: home) }
    let appSupport = home.appending(path: "Library/Application Support/Claude")
    let expected = [
        appSupport.appending(path: "claude-code-fixed/b/claude.app/Contents/MacOS/claude"),
        appSupport.appending(path: "claude-code-fixed/a/claude.app/Contents/MacOS/claude"),
        appSupport.appending(path: "claude-code/2.1.410/new/claude.app/Contents/MacOS/claude"),
        appSupport.appending(path: "claude-code/2.1.99/old/claude.app/Contents/MacOS/claude"),
    ]
    for (index, url) in expected.enumerated() {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        try files.setAttributes([
            .posixPermissions: 0o755,
            .modificationDate: Date(timeIntervalSince1970: Double(1_000 - index * 30)),
        ], ofItemAtPath: url.path(percentEncoded: false))
    }
    let incomplete = appSupport.appending(path: "claude-code/2.1.500/partial/claude.app/Contents/MacOS/claude")
    try files.createDirectory(at: incomplete.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: incomplete)

    #expect(Command.claudeDesktopExecutables(home: home) == expected)
}
