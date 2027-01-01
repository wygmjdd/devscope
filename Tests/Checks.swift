import Foundation
import os

@main enum Checks {
    static func main() throws {
        testPorts()
        try testLibrary()
        try testProgress()
        print("DevScope checks passed")
    }

    static func testProgress() throws {
        let received = OSAllocatedUnfairLock(initialState: [String]())
        let script = #"printf 'Fetching 2 sources…\r\n%131072s\n最后一行' >&2; printf '[]'; exit 1"#
        let json = try Command.run("/bin/sh", ["-c", script], allowExitOne: true) { line in
            received.withLock { $0.append(line) }
        }
        let lines = received.withLock { $0 }
        assert(json == "[]" && lines.count == 3 && lines[1].count == 4096 && lines.last == "最后一行")

        var progress = SkillProgress()
        func feed(_ line: String) { _ = progress.receive(.output(line)) }
        feed(lines[0])
        assert(progress.message.contains("2 个来源") && progress.fraction == nil)
        feed("Checking skills from source: owner/first")
        feed("Checking skills from source: owner/second")
        assert(progress.message.contains("2/2") && progress.fraction == 0.5)
        feed("Found 2 global update(s)")
        feed("Downloading 2 sources…")
        assert(progress.message.contains("下载") && progress.fraction == nil)
        feed("Updating first…")
        assert(progress.message.contains("1/2") && progress.message.contains("first"))
        feed("  \u{1B}[32m✓\u{1B}[0m Updated first")
        assert(progress.fraction == 0.5)
        feed("  ✗ Failed to update second")
        assert(progress.fraction == 1)
        assert(SkillProgress.clean("https://id:secret@example.com token=secret") == "https://***@example.com ***")
        let data = Data(#"{"name":"demo","status":"outdated","hash":"111","latestHash":"222"}"#.utf8)
        let result = try JSONDecoder().decode(UpdateResult.self, from: data)
        assert(result.detail.contains("111 → 222") && !result.current)
    }

    static func testPorts() {
        let parsed = Ports.parse("""
        ,state,
        Dev Helper.42,,
        tcp4 127.0.0.1:3000<->*:*,Listen,
        tcp6 ::1.3000<->*.*,Listen,
        tcp6 ::1.3000<->*.*,Listen,
        tcp4 127.0.0.1:60000<->127.0.0.1:443,Established,
        udp4 *:3000<->*:*,,
        udp4 *:*<->*:*,,
        udp4 127.0.0.1:1234<->127.0.0.1:10,,
        python3.12.71,,
        udp6 *.3000<->*.*,,
        """)
        let tcp = Endpoint(transport: "TCP", number: 3000)
        let udp = Endpoint(transport: "UDP", number: 3000)
        assert(parsed.count == 3)
        assert(Set(parsed.keys.map(\.endpoint)) == [tcp, udp])
        assert(parsed[.init(endpoint: tcp, pid: 42, name: "Dev Helper")] == ["127.0.0.1", "::1"])
        assert(parsed[.init(endpoint: udp, pid: 71, name: "python3.12")] == ["*"])
        let fallback = Ports.parseLSOF("""
        p42
        cDev Helper
        f1
        PTCP
        n127.0.0.1:3000
        f2
        PTCP
        n[::1]:3000
        f3
        PUDP
        n*:3000
        f4
        PUDP
        n*:*
        f5
        PUDP
        n127.0.0.1:1234->127.0.0.1:10
        p71
        cpython3.12
        f1
        PUDP
        n*:3000
        """)
        assert(fallback == parsed)
        let api = Container(id: String(repeating: "a", count: 64), name: "api")
        let dns = Container(id: String(repeating: "b", count: 64), name: "dns")
        let docker = Ports.containers("""
        \(api.id)\tapi\t127.0.0.1:3000->80/tcp, [::1]:3000->80/tcp, 9000/tcp
        \(dns.id)\tdns\t0.0.0.0:3000->53/udp
        """)
        assert(docker[tcp] == ["127.0.0.1": api, "::1": api])
        assert(docker[udp] == ["*": dns])

        func row(_ endpoint: Endpoint, _ process: String, _ container: Container? = nil, dir: String? = nil) -> Port {
            Port(endpoint: endpoint, pid: 42, process: process, addresses: ["*"],
                 directory: dir, container: container, processStart: 100)
        }
        let backend = "com.docker.backend"
        let a = row(tcp, backend, api), b = row(udp, backend, dns)
        assert(a.affected(in: [a, b]) == [a])
        assert(row(tcp, backend).stopRestriction != nil)
        let node = row(tcp, "node")
        assert(node.affected(in: [node, row(udp, "node")]).count == 2)
        assert(Port.startTime(1) == nil && Port.startTime(getpid()) == nil)
        let base = NSHomeDirectory() + "/work/msxf/imorph/"
        assert(row(tcp, "node", dir: base + "ai-insight-web").stopExplanation.contains("stop-web"))
        assert(row(tcp, "java", dir: base + "ai-chat-insight/insight-app").stopRestriction != nil)
    }

    static func testLibrary() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let library = SkillLibrary(home: home)
        let manifest = "---\nname: 'sample'\ndescription: >-\n  first line\n  second line\n---\n"
        func put(_ path: String) throws {
            let dir = home.appendingPathComponent(path)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try manifest.write(to: dir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        }
        try put(".agents/skills/sample")
        try put(".agents/skills/second")
        try put(".codex/skills/.system/native")
        try put(".codex/skills/sample")
        try put(".cursor/plugins/cache/market/plugin/version/skills/one")
        try put(".agents/skills/--unsafe")
        try fm.createDirectory(at: home.appendingPathComponent(".claude/skills"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: home.appendingPathComponent(".claude/skills/sample").path,
                                  withDestinationPath: "../../.agents/skills/sample")
        let source = #"{"source":"owner/sample","sourceUrl":"https://github.com/owner/sample.git","sourceType":"github","skillPath":"SKILL.md"}"#
        let lock = #"{"version":3,"skills":{"sample":\#(source),"second":\#(source),"--unsafe":\#(source)}}"#
        try lock.write(to: library.lockFile, atomically: true, encoding: .utf8)
        let catalog = library.scan()
        assert(catalog.skills.count == 6 && catalog.warning == nil)
        let selected = catalog.updateCandidates([:])
        assert(selected.map(\.key) == ["sample", "second"])
        func result(_ name: String, _ status: String) -> UpdateResult {
            UpdateResult(name: name, status: status, error: nil, reason: nil, hash: nil, latestHash: nil)
        }
        var results = ["sample": result("sample", "up_to_date"), "second": result("second", "outdated")]
        assert(catalog.updateCandidates(results).map(\.key) == ["second"])
        results["second"] = result("second", "updated")
        assert(catalog.updateCandidates(results).isEmpty)
        let skill = selected[0]
        assert(skill.kind == .managed && skill.hosts == ["Agents", "Claude Code"])
        assert(skill.name == "sample" && skill.summary == "first line second line")
        var progress = SkillProgress()
        var copying = [String]()
        let backup = try library.backup(selected) { event in
            if let message = progress.receive(event) { copying.append(message) }
        }
        assert(copying.count == 2 && copying[1].contains("2/2") && copying[1].contains("second"))
        let second = try String(contentsOf: backup.appendingPathComponent("second/SKILL.md"), encoding: .utf8)
        assert(second == manifest)
        let file = try String(contentsOf: backup.appendingPathComponent("sample/SKILL.md"), encoding: .utf8)
        let saved = try String(contentsOf: backup.appendingPathComponent(".skill-lock.json"), encoding: .utf8)
        assert(file == manifest && saved == lock)
        for invalid in [[], [skill, skill], [skill, catalog.skills.last!]] {
            do {
                _ = try library.run(invalid, update: true)
                assertionFailure("Invalid batches must not invoke the updater")
            } catch is Problem {}
        }
        let backups = try fm.contentsOfDirectory(atPath: library.backupFolder.path)
        assert(backups.count == 1)
        try "{}".write(to: library.lockFile, atomically: true, encoding: .utf8)
        assert(library.scan().warning != nil)
        try #"{"skills":{}}"#.write(to: library.lockFile, atomically: true, encoding: .utf8)
        do {
            _ = try library.run([skill], update: true)
            assertionFailure("A stale source must not invoke the updater")
        } catch is Problem {}
    }
}
