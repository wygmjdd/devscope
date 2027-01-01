import AppKit

extension NSColor {
    static let sea = NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.35, green: 0.91, blue: 0.78, alpha: 1)
                    : NSColor(srgbRed: 0, green: 0.41, blue: 0.36, alpha: 1)
    }
}

@MainActor func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
                      _ color: NSColor = .labelColor) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: size, weight: weight)
    field.textColor = color
    field.lineBreakMode = .byTruncatingTail
    field.maximumNumberOfLines = 1
    return field
}

@MainActor func symbol(_ name: String, size: CGFloat = 15) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
}

final class Canvas: NSView {
    override var isFlipped: Bool { true }
}

enum Section: Int, CaseIterable {
    case ports, tcp, udp, docker, projects, wifi, skills, managed, local, bundled, plugins

    var isPort: Bool { rawValue < Self.wifi.rawValue }
    var isSkill: Bool { rawValue >= Self.skills.rawValue }
    var item: (title: String, icon: String) {
        switch self {
        case .ports: ("全部端口", "network")
        case .tcp: ("TCP 监听", "antenna.radiowaves.left.and.right")
        case .udp: ("UDP 绑定", "dot.radiowaves.left.and.right")
        case .docker: ("Docker", "shippingbox")
        case .projects: ("开发项目", "terminal")
        case .wifi: ("随身 Wi-Fi", "wifi.router")
        case .skills: ("全部 Skills", "square.grid.2x2")
        case .managed: ("支持更新", "arrow.down.circle")
        case .local: ("本地安装", "folder")
        case .bundled: ("应用内置", "app.badge")
        case .plugins: ("插件提供", "puzzlepiece.extension")
        }
    }

    func matches(_ port: Port) -> Bool {
        switch self {
        case .tcp: port.endpoint.transport == "TCP"
        case .udp: port.endpoint.transport == "UDP"
        case .docker: port.isDocker
        case .projects: port.directory != nil
        default: self == .ports
        }
    }

    func matches(_ skill: Skill) -> Bool {
        switch self {
        case .managed: skill.kind == .managed
        case .local: skill.kind == .local
        case .bundled: skill.kind == .bundled
        case .plugins: skill.kind == .plugin
        default: self == .skills
        }
    }
}

final class NavigationButton: NSButton {
    var count = 0 {
        didSet {
            needsDisplay = true
            setAccessibilityLabel("\(Section.allCases[tag].item.title)，\(count)")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let section = Section(rawValue: tag) else { return }
        let selected = state == .on
        let ink: NSColor = selected ? .sea : .labelColor
        if selected || isHighlighted {
            (selected ? NSColor.sea : .labelColor).withAlphaComponent(isHighlighted ? 0.18 : 0.11).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        }
        let icon = symbol(section.item.icon)?.withSymbolConfiguration(
            .init(paletteColors: [selected ? .sea : .secondaryLabelColor]))
        icon?.draw(in: NSRect(x: 12, y: 9, width: 18, height: 18), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        (section.item.title as NSString).draw(at: NSPoint(x: 39, y: 8), withAttributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: selected ? .semibold : .regular), .foregroundColor: ink])
        guard section != .wifi else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: selected ? NSColor.sea : .secondaryLabelColor]
        let value = String(count) as NSString
        value.draw(at: NSPoint(x: bounds.width - 12 - value.size(withAttributes: attrs).width, y: 10), withAttributes: attrs)
    }
}

final class SelectionRow: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.sea.withAlphaComponent(0.10).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}

final class ListCell: NSTableCellView {
    override var isFlipped: Bool { true }
    let port = label("", 15, .semibold)
    let proto = label("", 11, .bold)
    let primary = label("", 14, .medium)
    let secondary = label("", 12, .regular, .secondaryLabelColor)
    let source = label("", 13)
    let host = label("", 12, .regular, .secondaryLabelColor)
    let status = label("", 13, .regular, .secondaryLabelColor)
    let action = NSButton()
    let operation = NSButton()
    let icon = NSImageView()
    var skills = false
    var header = false

    init(header: Bool = false) {
        super.init(frame: .zero)
        self.header = header
        icon.setAccessibilityElement(false)
        identifier = .init("cell")
        for view in [port, proto, primary, secondary, source, host, status, icon, action, operation] { addSubview(view) }
        if header {
            for field in [port, proto, primary, source, status] {
                field.font = .systemFont(ofSize: 12, weight: .medium)
                field.textColor = .secondaryLabelColor
            }
            operation.isHidden = true
            action.isHidden = true
        } else {
            port.font = .monospacedSystemFont(ofSize: 15, weight: .semibold)
            proto.alignment = .center
            action.isBordered = false
            action.bezelStyle = .regularSquare
            action.imagePosition = .imageOnly
            action.contentTintColor = .secondaryLabelColor
            operation.bezelStyle = .rounded
            operation.controlSize = .small
            operation.isHidden = true
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setHeader(skills: Bool) {
        self.skills = skills
        port.stringValue = skills ? "" : "端口"
        proto.stringValue = skills ? "" : "协议"
        primary.stringValue = skills ? "名称与说明" : "服务 / 进程"
        source.stringValue = skills ? "来源" : "绑定地址"
        status.stringValue = skills ? "管理" : "PID"
        needsLayout = true
    }

    func show(_ entry: Port, stopping: Bool) {
        skills = false
        port.stringValue = String(entry.endpoint.number)
        proto.stringValue = entry.endpoint.transport
        proto.textColor = entry.endpoint.transport == "TCP" ? .sea : .systemIndigo
        primary.stringValue = entry.service
        secondary.stringValue = entry.process == entry.service ? "" : entry.process
        source.stringValue = entry.address == "*" ? "所有接口" : entry.address
        source.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        status.stringValue = String(entry.pid)
        icon.image = symbol(entry.isDocker ? "shippingbox" : entry.directory != nil ? "terminal" : "macwindow")
        icon.contentTintColor = entry.isDocker ? .systemBlue : entry.directory != nil ? .sea : .secondaryLabelColor
        toolTip = [entry.service, entry.process + "  ·  PID " + String(entry.pid), entry.address, entry.directory]
            .compactMap { $0 }.joined(separator: "\n")
        operation.title = "停止"
        operation.isHidden = false
        operation.isEnabled = !stopping && entry.stopRestriction == nil
        operation.toolTip = entry.stopRestriction ?? "停止服务并关闭它占用的端口"
        operation.setAccessibilityLabel("停止 \(entry.service)，端口 \(entry.endpoint.number)")
        operation.setAccessibilityHelp(operation.toolTip)
        action.image = symbol("doc.on.doc", size: 14)
        action.toolTip = "复制本机地址和端口"
        action.setAccessibilityLabel("复制端口 \(entry.endpoint.number) 的地址")
        needsLayout = true
        needsDisplay = true
    }

    func show(_ skill: Skill, result: UpdateResult?, busy: Bool) {
        skills = true
        primary.stringValue = skill.name
        secondary.stringValue = skill.summary
        source.font = .systemFont(ofSize: 13)
        source.stringValue = skill.source
        host.stringValue = skill.host == skill.source ? "" : skill.host
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.stringValue = switch skill.kind {
        case .local: "本地"
        case .bundled: "内置"
        case .plugin: "插件"
        case .managed: result?.label ?? ""
        }
        status.textColor = result?.status == "outdated" ? .sea : .secondaryLabelColor
        toolTip = [skill.name, skill.summary, skill.host, skill.folder.path, result?.error, result?.reason]
            .compactMap { $0 }.joined(separator: "\n\n")
        operation.title = "更新"
        operation.isHidden = skill.kind != .managed || result?.current == true
        operation.toolTip = nil
        operation.setAccessibilityHelp(nil)
        operation.isEnabled = !busy
        operation.setAccessibilityLabel("更新 \(skill.name)")
        action.image = symbol("folder", size: 15)
        action.toolTip = "在访达中显示"
        action.setAccessibilityLabel("在访达中显示 \(skill.name)")
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width, y = bounds.midY
        let nameX: CGFloat = skills ? 10 : 150
        let sourceX = skills ? w * 0.51 : w - 316
        let stateX = w - (skills ? 128 : 178)
        let indent: CGFloat = (header || skills) ? 0 : 30
        let sub = !header && !secondary.stringValue.isEmpty
        let hasHost = skills && !header && !host.stringValue.isEmpty
        port.isHidden = skills
        proto.isHidden = skills
        icon.isHidden = skills || header
        host.isHidden = !hasHost
        secondary.isHidden = !sub
        port.frame = NSRect(x: 10, y: y - 10, width: 65, height: 20)
        proto.frame = NSRect(x: header ? 86 : 76, y: y - (header ? 10 : 7), width: 46, height: 17)
        icon.frame = NSRect(x: nameX, y: y - 10, width: 20, height: 20)
        primary.frame = NSRect(x: nameX + indent, y: y - (sub ? 20 : 10),
                               width: max(0, sourceX - nameX - indent - 14), height: 20)
        secondary.frame = NSRect(x: primary.frame.minX, y: y + 1, width: primary.frame.width, height: 18)
        source.frame = NSRect(x: sourceX, y: y - (hasHost ? 20 : 10), width: max(0, stateX - sourceX - 14), height: 20)
        host.frame = NSRect(x: sourceX, y: y + 1, width: source.frame.width, height: 18)
        let stacked = skills && !operation.isHidden && !status.stringValue.isEmpty
        status.frame = NSRect(x: stateX, y: y - (stacked ? 21 : 10), width: skills ? 78 : 66, height: 20)
        operation.frame = NSRect(x: skills ? stateX - 4 : w - 110, y: y - (stacked ? 1 : 13), width: 66, height: 26)
        action.frame = NSRect(x: w - 38, y: y - 15, width: 32, height: 30)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if !header && !skills {
            proto.textColor?.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: NSRect(x: 76, y: bounds.midY - 10, width: 46, height: 20),
                         xRadius: 6, yRadius: 6).fill()
        }
        NSColor.separatorColor.withAlphaComponent(0.25).setFill()
        NSRect(x: 8, y: bounds.height - 1, width: bounds.width - 16, height: 0.5).fill()
    }
}

final class BatchPicker: NSScrollView {
    private let choices: [NSButton]
    private let confirm: NSButton

    init(skills: [Skill], confirm: NSButton) {
        self.confirm = confirm
        choices = skills.map {
            NSButton(checkboxWithTitle: "\($0.key)   ·   \($0.source)", target: nil, action: nil)
        }
        let height = CGFloat(choices.count) * 28
        super.init(frame: NSRect(x: 0, y: 0, width: 430, height: min(height, 280)))
        hasVerticalScroller = true
        drawsBackground = false
        let list = Canvas(frame: NSRect(x: 0, y: 0, width: 408, height: height))
        for (i, box) in choices.enumerated() {
            box.frame = NSRect(x: 0, y: CGFloat(i) * 28, width: 408, height: 28)
            box.state = .on
            box.target = self
            box.action = #selector(changed)
            box.toolTip = box.title
            box.cell?.lineBreakMode = .byTruncatingTail
            list.addSubview(box)
        }
        documentView = list
        changed()
    }

    required init?(coder: NSCoder) { fatalError() }

    var indices: [Int] { choices.indices.filter { choices[$0].state == .on } }

    @objc private func changed() {
        let count = indices.count
        confirm.isEnabled = count > 0
        confirm.title = "更新 \(count) 项"
    }
}
