import Foundation

@main enum Checks {
    static func main() throws {
        testPorts()
        try testLibrary()
        print("DevScope checks passed")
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
        let selected = catalog.skills.filter { $0.kind == .managed }
        assert(selected.map(\.key) == ["sample", "second"])
        let skill = selected[0]
        assert(skill.kind == .managed && skill.hosts == ["Agents", "Claude Code"])
        assert(skill.name == "sample" && skill.summary == "first line second line")
        let backup = try library.backup(selected)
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
