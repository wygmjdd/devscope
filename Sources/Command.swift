import Foundation

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Command {
    static func run(_ path: String, _ arguments: [String], timeout: Int = 4,
                    environment: [String: String] = [:], allowExitOne: Bool = false,
                    onLine: (@Sendable (String) -> Void)? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["LC_ALL"] = "en_US.UTF-8"
        env["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = env.merging(environment) { _, new in new }
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        let diagnostics = onLine.map { _ in Pipe() }
        if let diagnostics { process.standardError = diagnostics }
        else { process.standardError = FileHandle.nullDevice }
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        let watchdog = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(timeout), execute: watchdog)
        defer { watchdog.cancel() }
        // Drain stderr while reading stdout so a full pipe cannot block the CLI's JSON response.
        let readers = DispatchGroup()
        if let diagnostics, let onLine {
            DispatchQueue.global().async(group: readers) {
                var line = [UInt8]()
                func flush() {
                    if !line.isEmpty { onLine(String(decoding: line, as: UTF8.self)) }
                    line.removeAll(keepingCapacity: true)
                }
                while true {
                    let chunk = diagnostics.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    for byte in chunk {
                        if byte == 10 || byte == 13 { flush() }
                        else if line.count < 4096 { line.append(byte) }
                    }
                }
                flush()
            }
        }
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        finished.wait()
        readers.wait()
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard process.terminationReason == .exit else { throw Problem("\(name) 超时或被终止") }
        guard process.terminationStatus == 0 || (allowExitOne && process.terminationStatus == 1 && !data.isEmpty)
        else { throw Problem("\(name) 运行失败（\(process.terminationStatus)）") }
        return String(decoding: data, as: UTF8.self)
    }
}
