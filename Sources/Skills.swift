import Foundation

struct Skill {
    enum Kind { case managed, local, bundled, plugin }
    let folder: URL
    let name: String
    let summary: String
    let kind: Kind
    let source: String
    var hosts: [String]

    var key: String { folder.lastPathComponent }
    var host: String { hosts.joined(separator: " · ") }
    var details: String { [name, summary, source, host, folder.path].joined(separator: " ") }
}

struct SkillLibrary {
    let home: URL
    var lockFile: URL { home.appendingPathComponent(".agents/.skill-lock.json") }
    var backupFolder: URL { home.appendingPathComponent("Library/Application Support/DevScope/Backups") }

    private struct Lock: Decodable {
        struct Entry: Decodable {
            let source: String
            let sourceUrl: String
            let sourceType: String
            let skillPath: String?

            var repository: String? {
                let repo = sourceType == "git" && source.hasPrefix("git@github.com:") && source.hasSuffix(".git")
                    ? String(source.dropFirst("git@github.com:".count).dropLast(4)) : source
                guard repo.range(of: #"^[a-zA-Z0-9_-]+/[a-zA-Z0-9_][a-zA-Z0-9_.-]*$"#, options: .regularExpression) != nil,
                      ["github", "git"].contains(sourceType),
                      ["git@github.com:\(repo).git", "https://github.com/\(repo).git", "https://github.com/\(repo)"].contains(sourceUrl),
                      let skillPath, !skillPath.hasPrefix("/"), !skillPath.split(separator: "/").contains(".."),
                      skillPath.split(separator: "/").last == "SKILL.md" else { return nil }
                return repo
            }
        }
        let skills: [String: Entry]
    }

    private func sources() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: lockFile.path) else { return [:] }
        let lock = try JSONDecoder().decode(Lock.self, from: Data(contentsOf: lockFile))
        return lock.skills.filter { key, _ in
            key.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$"#, options: .regularExpression) != nil
        }.compactMapValues(\.repository)
    }

    static func metadata(_ text: String) -> (name: String, summary: String) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.first == "---" else { return ("", "") }
        var name = "", summary = "", reading = false
        for line in lines.dropFirst() {
            if line == "---" { break }
            if reading && (line.isEmpty || line.first?.isWhitespace == true) {
                summary += " " + line.trimmingCharacters(in: .whitespaces)
                continue
            }
            reading = false
            if line.hasPrefix("name:") { name = String(line.dropFirst(5)) }
            if line.hasPrefix("description:") {
                summary = line.dropFirst(12).trimmingCharacters(in: .whitespaces)
                if [">", ">-", ">+", "|", "|-", "|+"].contains(summary) { summary = "" }
                reading = true
            }
        }
        let trim = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'"))
        return (name.trimmingCharacters(in: trim), summary.trimmingCharacters(in: trim))
    }

    struct Catalog {
        let skills: [Skill]
        let warning: String?

        func updateCandidates(_ results: [String: UpdateResult]) -> [Skill] {
            skills.filter { $0.kind == .managed && results[$0.key]?.current != true }
        }
    }

    func scan() -> Catalog {
        let fm = FileManager.default
        let locked = try? sources()
        var entries: [URL: Skill] = [:]
        var unreadable = false
        func children(_ folder: URL) -> [URL] {
            guard fm.fileExists(atPath: folder.path) else { return [] }
            do {
                return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            } catch {
                unreadable = true
                return []
            }
        }
        func add(_ root: URL, _ host: String, _ kind: Skill.Kind, source: String? = nil) {
            for item in children(root) {
                let folder = item.resolvingSymlinksInPath()
                let file = folder.appendingPathComponent("SKILL.md")
                guard fm.fileExists(atPath: file.path) else { continue }
                if let old = entries[folder] {
                    if !old.hosts.contains(host) { entries[folder]?.hosts.append(host) }
                    continue
                }
                let original = root.appendingPathComponent(item.lastPathComponent)
                let tracked = host == "Agents" && original.path == folder.path ? locked?[item.lastPathComponent] : nil
                var meta = (name: "", summary: "")
                do {
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount: 8192) ?? Data()
                    meta = Self.metadata(String(decoding: data, as: UTF8.self))
                } catch { unreadable = true }
                entries[folder] = Skill(folder: folder, name: meta.name.isEmpty ? item.lastPathComponent : meta.name,
                    summary: meta.summary, kind: tracked != nil ? .managed : kind,
                    source: tracked ?? source ?? host, hosts: [host])
            }
        }
        let roots = [(".agents", "Agents"), (".codex", "Codex"), (".claude", "Claude Code"),
                     (".cursor", "Cursor"), (".pencil", "Pencil"), (".codebuddy", "CodeBuddy"),
                     (".kiro", "Kiro"), (".mavis", "Mavis"), (".minimax", "MiniMax"), (".config/alma", "Alma")]
        for (path, host) in roots { add(home.appendingPathComponent(path + "/skills"), host, .local) }
        add(home.appendingPathComponent(".codex/skills/.system"), "Codex", .bundled)
        add(home.appendingPathComponent(".cursor/skills-cursor"), "Cursor", .bundled)
        if home.path == NSHomeDirectory() {
            add(URL(fileURLWithPath: "/Applications/Orca.app/Contents/Resources/native-chat-visuals/skills"), "Orca", .bundled)
        }
        for (path, host) in roots where [".codex", ".cursor", ".claude"].contains(path) {
            for market in children(home.appendingPathComponent(path + "/plugins/cache")) {
                for plugin in children(market) {
                    for version in children(plugin) {
                        add(version.appendingPathComponent("skills"), host, .plugin, source: plugin.lastPathComponent)
                    }
                }
            }
        }
        for plugin in children(home.appendingPathComponent(".vscode/extensions")) {
            add(plugin.appendingPathComponent("skills"), "VS Code", .plugin, source: plugin.lastPathComponent)
        }
        let sorted = entries.values.sorted {
            if ($0.kind == .managed) != ($1.kind == .managed) { return $0.kind == .managed }
            if $0.name == $1.name { return $0.folder.path < $1.folder.path }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let warning = locked == nil ? "无法读取安装记录，已停用更新" : (unreadable ? "部分 Skill 无法读取" : nil)
        return Catalog(skills: sorted, warning: warning)
    }
}

struct UpdateResult: Decodable {
    let name: String
    let status: String
    let error: String?
    let reason: String?
    let hash: String?
    let latestHash: String?

    var current: Bool { status == "updated" || status == "up_to_date" }

    var detail: String {
        let versions = [hash, latestHash].compactMap { $0 }.map { String($0.prefix(10)) }.joined(separator: " → ")
        let info = SkillProgress.clean(error ?? reason ?? versions)
        return "\(name)  ·  \(label)" + (info.isEmpty ? "" : "  ·  " + info)
    }

    var label: String {
        switch status {
        case "updated": "已更新"
        case "up_to_date": "已是最新"
        case "outdated": "有更新"
        case "missing": "未安装"
        case "skipped": "已跳过"
        default: "失败"
        }
    }
}

struct SkillProgress {
    enum Event {
        case copying(Int, Int, String)
        case backup(String)
        case command(String)
        case output(String)
    }

    var message = ""
    private(set) var fraction: Double?
    private var total = 0
    private var completed = 0

    static func clean(_ text: String) -> String {
        text.replacing(/\u{1B}\[[0-9;?]*[a-zA-Z]/, with: "")
            .replacing(/https?:\/\/[^\s\/@]+@/, with: "https://***@")
            .replacing(/(?i)(?:bearer\s+|(?:token|password|_auth)\s*[=:]\s*)\S+|(?:gh[pousr]_|github_pat_|npm_)[a-zA-Z0-9_]{16,}/, with: "***")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Only the final JSON decides success. CLI lines describe the current phase.
    mutating func receive(_ event: Event) -> String? {
        switch event {
        case .copying(let index, let count, let name):
            message = "正在备份 \(index + 1)/\(count)  ·  \(name)"
            fraction = Double(index) / Double(count)
            return message
        case .backup(let folder):
            fraction = nil
            message = "备份完成，准备更新"
            return "已备份至 \(folder)"
        case .command(let command):
            message = "正在启动 skills CLI"
            return "$ " + command
        case .output(let text):
            let line = Self.clean(text)
            guard !line.isEmpty, line != "│", !line.hasPrefix("still working:") else { return nil }
            if let match = line.firstMatch(of: /^Fetching ([0-9]+) source/) {
                total = Int(match.1) ?? 0
                message = "正在获取 \(total) 个来源"
            } else if line.hasPrefix("Checking skills from source: ") {
                let source = line.dropFirst("Checking skills from source: ".count)
                message = "正在检查来源 \(position)  ·  \(source)"
                if completed < total {
                    fraction = Double(completed) / Double(total)
                    completed += 1
                }
            } else if let match = line.firstMatch(of: /^Found ([0-9]+) global update/) {
                total = Int(match.1) ?? 0
                completed = 0
                fraction = nil
                message = "发现 \(total) 个更新，准备下载"
            } else if line.hasPrefix("Downloading ") {
                message = "正在下载 \(total) 个更新"
            } else if line.hasPrefix("Downloaded ") {
                message = "下载完成，正在准备安装"
            } else if line.hasPrefix("Updating ") {
                message = "正在安装 \(position)  ·  \(line.dropFirst("Updating ".count))"
            } else if completed < total && (line.hasPrefix("✓ Updated ") || line.hasPrefix("✗ Failed to update ")) {
                completed += 1
                fraction = Double(completed) / Double(total)
                message = "已处理 \(completed)/\(total) 个更新"
            }
            return line
        }
    }

    private var position: String { total > completed ? "\(completed + 1)/\(total)" : "" }
}

extension SkillLibrary {
    func backup(_ selected: [Skill], progress: (SkillProgress.Event) -> Void = { _ in }) throws -> URL {
        let fm = FileManager.default
        let now = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let name = selected.count == 1 ? selected[0].key : "batch"
        let dir = backupFolder.appendingPathComponent("\(now)-\(name)-\(UUID().uuidString.prefix(6))")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.copyItem(at: lockFile, to: dir.appendingPathComponent(lockFile.lastPathComponent))
        for (index, skill) in selected.enumerated() {
            progress(.copying(index, selected.count, skill.key))
            try fm.copyItem(at: skill.folder, to: dir.appendingPathComponent(skill.key))
        }
        return dir
    }

    func run(_ selected: [Skill], update: Bool,
             progress: @escaping @Sendable (SkillProgress.Event) -> Void = { _ in }) throws -> [UpdateResult] {
        guard !selected.isEmpty, Set(selected.map { $0.key.lowercased() }).count == selected.count
        else { throw Problem("请选择有效且不重复的 Skill") }
        let locked = try sources()
        for skill in selected {
            let expected = home.appendingPathComponent(".agents/skills/" + skill.key)
            guard skill.kind == .managed, locked[skill.key] == skill.source,
                  expected.path == skill.folder.path, expected.resolvingSymlinksInPath().path == expected.path,
                  FileManager.default.fileExists(atPath: expected.appendingPathComponent("SKILL.md").path)
            else { throw Problem("安装记录或路径已改变，请刷新后重试") }
        }
        let npx = "/opt/homebrew/bin/npx"
        guard FileManager.default.isExecutableFile(atPath: npx) else { throw Problem("找不到 \(npx)，请检查 Node.js 安装") }
        if update {
            let folder = try backup(selected, progress: progress)
            progress(.backup(folder.path))
        }
        let args = ["--yes", "--prefer-offline", "skills@1.12.2", update ? "update" : "check",
                    "--global", "--json", "--no-config"] + (update ? ["--yes"] : []) + selected.map(\.key)
        progress(.command(([npx] + args).joined(separator: " ")))
        let text = try Command.run(npx, args, timeout: 120,
                                  environment: ["HOME": home.path, "XDG_STATE_HOME": "", "NO_COLOR": "1", "ACCESSIBLE": "1"],
                                  allowExitOne: true, onLine: { progress(.output($0)) })
        guard let results = try? JSONDecoder().decode([UpdateResult].self, from: Data(text.utf8)),
              results.map(\.name).sorted() == selected.map(\.key).sorted()
        else { throw Problem("未收到完整的更新结果，请检查网络和安装记录") }
        return results
    }
}
