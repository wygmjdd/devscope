import Foundation
import Darwin

struct Endpoint: Hashable {
    let transport: String
    let number: UInt16
}

struct Container: Hashable {
    let id: String
    let name: String
}

struct Port: Equatable {
    let endpoint: Endpoint
    let pid: Int32
    let process: String
    let addresses: [String]
    let directory: String?
    let container: Container?
    let processStart: UInt64?

    var isDocker: Bool { process.hasPrefix("com.docker.") }
    var service: String {
        if let container { return container.name }
        guard let directory else { return process }
        let url = URL(fileURLWithPath: directory)
        let name = url.lastPathComponent
        guard ["preview", "site", "dist", "build"].contains(name) else { return name }
        var parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == ".build" { parent.deleteLastPathComponent() }
        return parent.lastPathComponent + "/" + name
    }

    var address: String { addresses.joined(separator: ", ") }
    var details: String {
        [service, process, String(pid), endpoint.transport, String(endpoint.number), address, directory ?? ""]
            .joined(separator: " ")
    }
}

enum Ports {
    struct Socket: Hashable {
        let endpoint: Endpoint
        let pid: Int32
        let name: String
    }

    static func parse(_ text: String) -> [Socket: Set<String>] {
        var sockets: [Socket: Set<String>] = [:]
        var pid: Int32?
        var name = ""
        for line in text.split(separator: "\n") {
            guard let arrow = line.range(of: "<->") else {
                // nettop prefixes each group with process-name.pid, followed by the selected CSV columns.
                pid = nil
                guard line.hasSuffix(",,"), let dot = line.lastIndex(of: ".") else { continue }
                pid = Int32(line[line.index(after: dot)...].dropLast(2))
                name = String(line[..<dot])
                continue
            }
            let tcp = line.hasPrefix("tcp")
            let peer = line[arrow.upperBound...]
            guard let pid, peer.first == "*", tcp ? peer.hasSuffix(",Listen,") : line.hasPrefix("udp") else { continue }
            let local = line[..<arrow.lowerBound].dropFirst(5)
            // macOS separates IPv6 ports with a dot and IPv4 ports with a colon.
            guard let delimiter = local.lastIndex(where: { $0 == ":" || $0 == "." }),
                  let number = UInt16(local[local.index(after: delimiter)...]), number != 0 else { continue }
            let key = Endpoint(transport: tcp ? "TCP" : "UDP", number: number)
            sockets[Socket(endpoint: key, pid: pid, name: name), default: []].insert(String(local[..<delimiter]))
        }
        return sockets
    }

    static func parseLSOF(_ text: String) -> [Socket: Set<String>] {
        var sockets: [Socket: Set<String>] = [:]
        var pid: Int32?
        var name = "", transport = ""
        for line in text.split(separator: "\n") {
            let value = line.dropFirst()
            switch line.first {
            case "p": pid = Int32(value); name = ""
            case "c": name = String(value)
            case "f": transport = ""
            case "P": transport = String(value)
            case "n":
                guard let pid, !name.isEmpty, transport == "TCP" || transport == "UDP",
                      !value.contains("->"), let colon = value.lastIndex(of: ":"),
                      let port = UInt16(value[value.index(after: colon)...]), port > 0 else { continue }
                let endpoint = Endpoint(transport: transport, number: port)
                let ip = value[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                sockets[Socket(endpoint: endpoint, pid: pid, name: name), default: []].insert(ip)
            default: break
            }
        }
        return sockets
    }

    static let dockerHost = "unix://" + NSHomeDirectory() + "/.docker/run/docker.sock"

    static func containers(_ text: String) -> [Endpoint: [String: Container]] {
        var names: [Endpoint: [String: Container]] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 3, parts[0].count == 64, parts[0].allSatisfy(\.isHexDigit) else { continue }
            let container = Container(id: String(parts[0]), name: String(parts[1]))
            for mapping in parts[2].components(separatedBy: ", ") {
                let pair = mapping.components(separatedBy: "->")
                guard pair.count == 2, let colon = pair[0].lastIndex(of: ":"),
                      let number = UInt16(pair[0][pair[0].index(after: colon)...]),
                      let transport = pair[1].split(separator: "/").last else { continue }
                let ip = pair[0][..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                let key = Endpoint(transport: transport.uppercased(), number: number)
                names[key, default: [:]][ip == "0.0.0.0" || ip == "::" ? "*" : ip] = container
            }
        }
        return names
    }

    private static func previewDirectory(_ pid: Int32) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = Int(ARG_MAX)
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 3, &bytes, &length, nil, 0) == 0, length > 4 else { return nil }
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard count > 3, let end = bytes[4..<length].firstIndex(of: 0) else { return nil }
        // Stop at argc. Never treat environment variables as arguments or display a command line.
        let args = bytes[end..<length].drop(while: { $0 == 0 }).split(separator: 0, maxSplits: count,
            omittingEmptySubsequences: false).prefix(count).map { String(decoding: $0, as: UTF8.self) }
        guard args.dropFirst().starts(with: ["-m", "http.server"]),
              let flag = args.firstIndex(where: { $0 == "--directory" || $0 == "-d" }),
              flag + 1 < args.count, args[flag + 1].hasPrefix("/") else { return nil }
        return args[flag + 1]
    }

    private static func project(_ pid: Int32, process: String) -> String? {
        let runtimes = ["node", "java", "python", "deno", "bun", "ruby", "go", "php", "uvicorn", "gunicorn", "dotnet", "ngrok"]
        guard runtimes.contains(where: { process.lowercased().hasPrefix($0) }) else { return nil }
        if process.lowercased().hasPrefix("python"), let dir = previewDirectory(pid) { return dir }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        guard path.count > 1, path != NSHomeDirectory() else { return nil }
        return path
    }

    struct Snapshot {
        let rows: [Port]
        let limited: Bool
    }

    static func scan() throws -> Snapshot {
        let output = try? Command.run("/usr/bin/nettop", ["-n", "-L", "1", "-J", "state"])
        var sockets = parse(output ?? "")
        let limited = sockets.isEmpty
        if limited {
            let text = try Command.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-FpcPn"])
            sockets = parseLSOF(text)
            guard !sockets.isEmpty else { throw Problem("未读取到端口，请检查系统权限并重试") }
        }
        var docker: [Endpoint: [String: Container]] = [:]
        if sockets.keys.contains(where: { $0.name.hasPrefix("com.docker.") }),
           let output = try? Command.run("/usr/local/bin/docker",
              ["-H", dockerHost, "ps", "--no-trunc", "--format", "{{.ID}}\t{{.Names}}\t{{.Ports}}"], timeout: 2) {
            docker = containers(output)
        }
        let ports = sockets.map { key, hosts in
            var buffer = [UInt8](repeating: 0, count: 256)
            let n = limited ? 0 : Int(proc_name(key.pid, &buffer, UInt32(buffer.count)))
            let name = n > 0 ? String(decoding: buffer.prefix(n), as: UTF8.self) : key.name
            let addresses = hosts.sorted()
            let mapped = addresses.compactMap { docker[key.endpoint]?[$0] }
            let unique = name.hasPrefix("com.docker.") && mapped.count == addresses.count && Set(mapped).count == 1
            return Port(endpoint: key.endpoint, pid: key.pid, process: name,
                        addresses: addresses, directory: project(key.pid, process: name),
                        container: unique ? mapped.first : nil, processStart: Port.startTime(key.pid))
        }.sorted {
            ($0.endpoint.number, $0.endpoint.transport, $0.pid) < ($1.endpoint.number, $1.endpoint.transport, $1.pid)
        }
        return Snapshot(rows: ports, limited: limited)
    }
}
