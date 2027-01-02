import Darwin
import Foundation

enum Command {
    static func read(_ provider: Provider) throws -> Snapshot {
        guard let executable = executable(for: provider) else { throw ReadError.missing(provider) }
        switch provider {
        case .codex:
            let rpc = """
            {"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotabar","title":"QuotaBar","version":"1.0.0"}}}
            {"method":"initialized"}
            {"id":2,"method":"account/rateLimits/read"}
            """ + "\n"
            let data = try run(provider, executable, ["app-server"], input: rpc, responseID: 2)
            return try QuotaReader.codex(data)
        case .antigravity:
            let data = try run(provider, executable, ["usage", "--json"])
            return try QuotaReader.antigravity(data)
        case .grok:
            return try QuotaReader.grok(run(provider, executable, ["usage", "--json"]))
        case .claude:
            let versionOutput = try run(provider, executable, ["--version"])
            let version = String(decoding: versionOutput, as: UTF8.self).split(whereSeparator: \.isWhitespace).first
            guard let version,
                  version.wholeMatch(of: /^\d+\.\d+\.\d+$/) != nil,
                  version.compare("2.1.235", options: .numeric) != .orderedAscending else {
                throw ReadError.unsupported(.claude)
            }
            let data = try run(provider, executable, [
                "-p", "/usage", "--output-format", "json", "--setting-sources", "",
                "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
                "--no-session-persistence", "--tools", "", "--settings", #"{"disableAllHooks":true}"#,
            ])
            return try QuotaReader.claude(data)
        }
    }

    private static func executable(for provider: Provider) -> URL? {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        var candidates: [URL] = []
        if provider == .codex {
            let app = URL(fileURLWithPath: "/Applications/ChatGPT.app")
            candidates.append(app.appending(path: "Contents/Resources/codex-cli/bin/codex"))
        }

        let providedPath = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let directories = providedPath + ["/opt/homebrew/bin", "/usr/local/bin",
                                          home.appending(path: ".local/bin").path(), home.appending(path: "bin").path()]
        candidates += directories.filter { $0.hasPrefix("/") }.map {
            URL(fileURLWithPath: $0).appending(path: provider.commandName)
        }

        switch provider {
        case .codex:
            candidates.append(home.appending(path: ".codex/bin/codex"))
        case .antigravity:
            candidates += [home.appending(path: ".local/share/agy/bin/agy"),
                           home.appending(path: ".agy/bin/agy"),
                           home.appending(path: ".gemini/antigravity-cli/bin/agy")]
        case .grok:
            candidates.append(home.appending(path: ".grok/bin/grok"))
        case .claude:
            let nvm = home.appending(path: ".nvm/versions/node")
            let versions = (try? files.contentsOfDirectory(atPath: nvm.path())) ?? []
            candidates += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                .map { nvm.appending(path: $0).appending(path: "bin/claude") }
        }
        return candidates.first { files.isExecutableFile(atPath: $0.path()) }
    }

    private static func run(
        _ provider: Provider, _ executable: URL, _ arguments: [String],
        input: String? = nil, responseID: Int? = nil
    ) throws -> Data {
        let process = Process()
        let output = Pipe()
        let inputPipe = input.map { _ in Pipe() }
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "QuotaBar")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        if provider == .claude {
            // The usage command can inspect project history. It only needs its own CLI data here.
            let documents = files.homeDirectoryForCurrentUser.appending(path: "Documents").path()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            process.arguments = [
                "-D", "QUOTABAR_DOCUMENTS=\(documents)",
                "-p", #"(version 1) (allow default) (deny file-read* file-write* (subpath (param "QUOTABAR_DOCUMENTS")))"#,
                executable.path(),
            ] + arguments
        } else {
            process.executableURL = executable
            process.arguments = arguments
        }
        process.currentDirectoryURL = directory
        process.standardInput = inputPipe ?? FileHandle.nullDevice
        process.standardOutput = output
        let diagnostics = provider == .grok ? Pipe() : nil
        process.standardError = diagnostics ?? FileHandle.nullDevice

        var environment = ProcessInfo.processInfo.environment
        for key in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "ANTHROPIC_API_KEY",
                    "ANTHROPIC_AUTH_TOKEN", "OPENAI_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY",
                    "XAI_API_KEY", "GROK_API_KEY", "OLDPWD", "INIT_CWD"] {
            environment.removeValue(forKey: key)
        }
        let localBin = files.homeDirectoryForCurrentUser.appending(path: ".local/bin").path()
        environment["PATH"] = [executable.deletingLastPathComponent().path(), localBin,
                               "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
                               environment["PATH"] ?? ""].joined(separator: ":")
        environment["PWD"] = directory.path()
        environment["DISABLE_AUTOUPDATER"] = "1"
        if provider == .claude { environment["CLAUDE_CODE_SAFE_MODE"] = "1" }
        environment["NO_COLOR"] = "1"
        process.environment = environment

        do { try process.run() } catch { throw ReadError.failed(provider) }
        defer {
            if process.isRunning {
                process.terminate()
                let grace = ProcessInfo.processInfo.systemUptime + 0.25
                while process.isRunning && ProcessInfo.processInfo.systemUptime < grace {
                    Thread.sleep(forTimeInterval: 0.02)
                }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            process.waitUntilExit()
        }
        if let input, let inputPipe {
            try inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        }

        let deadline = ProcessInfo.processInfo.systemUptime + 15
        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        var lineStart = 0
        var descriptors = [pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)]
        if let diagnostics {
            descriptors.append(pollfd(fd: diagnostics.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0))
        }
        var diagnosticBytes = Data()

        while ProcessInfo.processInfo.systemUptime < deadline {
            let ready = descriptors.withUnsafeMutableBufferPointer {
                poll($0.baseAddress, nfds_t($0.count), 200)
            }
            if ready < 0 && errno != EINTR { throw ReadError.failed(provider) }
            guard ready > 0 else { continue }
            for index in descriptors.indices where descriptors[index].revents != 0 {
                let fd = descriptors[index].fd
                let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
                if count < 0 {
                    if errno == EINTR { continue }
                    throw ReadError.failed(provider)
                }
                if count == 0 {
                    descriptors[index].fd = -1
                    continue
                }
                if index == 0 {
                    bytes.append(contentsOf: buffer.prefix(count))
                } else {
                    diagnosticBytes.append(contentsOf: buffer.prefix(count))
                }
            }
            guard bytes.count + diagnosticBytes.count <= 1_048_576 else { throw ReadError.unsupported(provider) }
            if let responseID {
                while let end = bytes[lineStart...].firstIndex(of: 10) {
                    let object = try? JSONSerialization.jsonObject(with: bytes[lineStart..<end]) as? [String: Any]
                    if object?["id"] as? Int == responseID { return bytes }
                    lineStart = end + 1
                }
            }
            if descriptors.allSatisfy({ $0.fd < 0 }) {
                return bytes.isEmpty ? diagnosticBytes : bytes
            }
        }
        throw ReadError.timeout(provider)
    }
}
