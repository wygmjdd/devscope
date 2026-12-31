import Foundation
import Darwin

extension Port {
    private static func info(_ pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    static func startTime(_ pid: Int32) -> UInt64? {
        guard pid != getpid(), let info = info(pid), info.pbi_uid == getuid(), info.pbi_ruid == getuid(),
              info.pbi_uid != 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard n > 0 else { return nil }
        let path = String(decoding: buffer.prefix(Int(n)), as: UTF8.self)
        guard !["/System/", "/usr/libexec/", "/usr/sbin/"].contains(where: path.hasPrefix) else { return nil }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }

    private static let imorph = NSHomeDirectory() + "/work/msxf/imorph/"
    private static let commands = ["ai-insight-web": ("web", "stop-web"), "ai-imorph-voip": ("voip", "stop-voip"),
                                   "iMorph-SelfPlay": ("self-play-algorithm", "stop-self-play"), "ragflow": ("ragflow-api", "stop-ragflow")]

    private var imorphProject: String? {
        guard let directory, directory.hasPrefix(Self.imorph), process != "ngrok",
              let component = directory.dropFirst(Self.imorph.count).split(separator: "/").first else { return nil }
        return String(component)
    }

    var stopRestriction: String? {
        if isDocker {
            guard let container else { return "未能唯一识别容器，不能停止 Docker 后台进程" }
            return container.name == "ai-insight-agent-lite-local" ? "由 Imorph 统一管理，无法单独停止" : nil
        }
        guard processStart != nil else { return "系统进程、其他用户或无法验证身份的进程不可停止" }
        if let project = imorphProject, Self.commands[project] == nil {
            return "Imorph 统一脚本不支持单独停止此服务"
        }
        return nil
    }

    var stopExplanation: String {
        if let container {
            return "将停止容器 \(container.name)，关闭其全部映射端口。Docker 等待 10 秒后可能强制结束进程。"
        }
        if let project = imorphProject, let (_, command) = Self.commands[project] {
            let extra = command == "stop-ragflow" ? "同时停止 RAGFlow worker。" : ""
            return "将执行 start-local.sh \(command)。\(extra)若整套 Imorph 在前台联动运行，脚本可能同时停止其他服务。"
        }
        return "将向 \(process)（PID \(pid)）发送 SIGTERM。该进程会关闭所有监听端口，请先保存未完成的工作。"
    }

    func affected(in rows: [Port]) -> [Port] {
        if let container { return rows.filter { $0.container == container } }
        return rows.filter { $0.pid == pid }
    }

    private func stopManaged(_ service: String, command: String) throws {
        let script = Self.imorph + "start-local.sh"
        let status = try Command.run(script, ["status"])
        // The script tracks a launcher PID for some services, while its child owns the socket.
        let line = status.split(separator: "\n").first { $0.hasPrefix(service + " ") }
        let fields = line?.split(whereSeparator: { $0.isWhitespace }) ?? []
        guard fields.count >= 3, fields[1] == "running", fields[2].hasPrefix("pid="),
              let owner = Int32(fields[2].dropFirst(4)), owner > 1
        else { throw Problem("未找到 Imorph 的托管进程，已取消停止") }
        var current = pid
        while current != owner, let parent = Self.info(current)?.pbi_ppid, parent > 1, parent != current {
            current = Int32(parent)
        }
        guard current == owner, Self.startTime(pid) == processStart else { throw Problem("托管进程与当前服务不匹配") }
        _ = try Command.run(script, [command], timeout: 60)
    }

    func stop(confirmed: [Port]) throws {
        if let reason = stopRestriction { throw Problem(reason) }
        let current = affected(in: try Ports.scan().rows)
        guard current.contains(self), current == confirmed else { throw Problem("端口或服务已变化，请刷新后重新确认") }
        if let container {
            _ = try Command.run("/usr/local/bin/docker", ["-H", Ports.dockerHost, "stop", "--timeout", "10", container.id], timeout: 25)
        } else if let project = imorphProject, let (name, command) = Self.commands[project] {
            try stopManaged(name, command: command)
        } else {
            guard let processStart, Self.startTime(pid) == processStart else { throw Problem("进程身份已变化，已取消停止") }
            guard kill(pid, SIGTERM) == 0 else { throw Problem("停止失败，\(String(cString: strerror(errno)))") }
        }
        let endpoints = Set(confirmed.map(\.endpoint))
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.25)
            let rows = try Ports.scan().rows
            if !rows.contains(where: { $0.pid == pid && endpoints.contains($0.endpoint) }) { return }
        }
        throw Problem("已发出停止请求，但仍检测到该服务的端口。请稍后刷新确认。")
    }
}
