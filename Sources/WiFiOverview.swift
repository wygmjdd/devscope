import AppKit

struct WiFiReadings: Decodable, Equatable {
    struct Client: Decodable, Equatable {
        let name: String
        let address: String
    }

    var login = false
    var hasPanel: Bool?
    var metrics: [String: String] = [:]
    var clients: [Client]?

    var hasData: Bool { !metrics.isEmpty || clients != nil }

    mutating func include(_ page: Self) {
        guard !page.login else { self = page; return }
        // A login redirect can show a blank page before the first status values arrive.
        guard page.hasData || page.hasPanel == true else { return }
        if page.hasPanel == true { hasPanel = true }
        login = false
        if let list = page.clients {
            clients = list
            metrics["online"] = nil
        } else if let count = page.metrics["online"], Int(count) != clients?.count {
            clients = nil
        }
        metrics.merge(page.metrics) { _, new in new }
    }
}

final class WiFiOverview: NSView, NSTableViewDataSource {
    override var isFlipped: Bool { true }
    private(set) var readings = WiFiReadings()
    private var lastPage: WiFiReadings?
    private let items = [
        ("battery", "电池电量", "bolt"), ("signal", "蜂窝信号", "antenna.radiowaves.left.and.right"),
        ("carrier", "运营商", "simcard"), ("network", "网络类型", "network"),
        ("used", "已用流量", "chart.bar"), ("remaining", "剩余流量", "chart.pie"),
        ("down", "下载速度", "arrow.down.circle"), ("up", "上传速度", "arrow.up.circle")
    ]
    private let radio = [
        ("charging", "充电状态", "powerplug"), ("mobile", "数据连接", "arrow.up.arrow.down"),
        ("band", "工作频段", "waveform"), ("uptime", "运行时长", "clock")
    ]
    private var fields: [(NSImageView, NSTextField, NSTextField)] = []
    private let devices = label("联网设备", 17, .semibold)
    private let sms = label("", 13, .regular, .secondaryLabelColor)
    private let empty = label("", 13, .regular, .secondaryLabelColor)
    private let note = label("", 12, .regular, .secondaryLabelColor)
    private let scroll = NSScrollView()
    private let table = NSTableView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        for (_, title, _) in items {
            let image = NSImageView()
            image.contentTintColor = .sea
            image.setAccessibilityElement(false)
            let caption = label(title, 13, .medium, .secondaryLabelColor)
            let value = label("—", 21, .semibold)
            value.font = .monospacedDigitSystemFont(ofSize: 21, weight: .semibold)
            fields.append((image, caption, value))
            for view in [image, caption, value] { addSubview(view) }
        }
        for title in ["设备名称", "IP 地址"] {
            let column = NSTableColumn(identifier: .init(title))
            column.title = title
            column.isEditable = false
            table.addTableColumn(column)
        }
        table.style = .plain
        table.rowHeight = 30
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.allowsColumnReordering = false
        table.backgroundColor = .clear
        table.dataSource = self
        table.setAccessibilityLabel("联网设备列表")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        empty.alignment = .center
        sms.alignment = .right
        for view in [devices, sms, scroll, empty, note] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ page: WiFiReadings?) {
        if let page, page == lastPage { return }
        lastPage = page
        let oldClients = readings.clients
        if let page { readings.include(page) } else { readings = WiFiReadings() }
        let data = readings.metrics
        let showRadio = radio.contains { data[$0.0] != nil } && !items.suffix(4).contains { data[$0.0] != nil }
        func previous(_ key: String) -> String {
            data[key] != nil && page?.metrics[key] == nil ? " · 上次" : ""
        }
        for (i, item) in items.enumerated() {
            let (key, title, icon) = showRadio && i >= 4 ? radio[i - 4] : item
            let (image, caption, value) = fields[i]
            image.image = symbol(icon, size: 14)
            caption.stringValue = title + previous(key)
            value.stringValue = data[key] ?? "—"
            value.textColor = page?.metrics[key] == nil ? .secondaryLabelColor : .labelColor
            value.toolTip = data[key]
        }
        devices.stringValue = "联网设备"
        if let count = data["online"] {
            devices.stringValue += "  \(count) 台" + previous("online")
        } else if let list = readings.clients {
            devices.stringValue += "  ·  列出 \(list.count) 台"
        }
        if readings.clients != nil && page?.clients == nil { devices.stringValue += "（上次列表）" }
        sms.stringValue = data["sms"].map { "未读短信  \($0)" + previous("sms") } ?? ""
        if oldClients != readings.clients { table.reloadData() }
        scroll.isHidden = readings.clients?.isEmpty != false
        empty.isHidden = !scroll.isHidden
        if page == nil {
            empty.stringValue = "连接设备后，可在这里查看设备名称和 IP 地址"
            note.stringValue = "请先确认 Mac 已连接到你的随身 Wi-Fi。其他网络也可能使用相同的地址。"
        } else {
            if page?.metrics["online"] == "0" {
                empty.stringValue = "当前没有联网设备"
            } else if readings.hasPanel == true {
                empty.stringValue = data["online"] == nil ? "在设备网页选择「面板接口区」查看连接数量" : "面板只提供连接数量，没有设备名称和 IP 地址"
            } else {
                empty.stringValue = "在「设备网页」中打开联网设备列表，可读取设备名称和 IP 地址"
            }
            note.stringValue = showRadio ? "前台每 3 秒读取一次。面板未提供流量和网速。「上次」表示先前读到的值。" :
                "前台每 3 秒读取当前页面。「上次」表示之前页面的读数，— 表示尚未读到。"
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        for (i, field) in fields.enumerated() {
            let x = CGFloat(i % 4) * w / 4 + 16, y = CGFloat(i / 4) * 100 + 16
            field.0.frame = NSRect(x: x, y: y, width: 18, height: 18)
            field.1.frame = NSRect(x: x + 24, y: y, width: w / 4 - 48, height: 20)
            field.2.frame = NSRect(x: x, y: y + 25, width: w / 4 - 24, height: 32)
        }
        devices.frame = NSRect(x: 6, y: 214, width: w - 185, height: 26)
        sms.frame = NSRect(x: w - 184, y: 218, width: 176, height: 22)
        scroll.frame = NSRect(x: 4, y: 250, width: w - 8, height: max(0, h - 292))
        empty.frame = NSRect(x: 0, y: scroll.frame.midY - 10, width: w, height: 22)
        note.frame = NSRect(x: 6, y: h - 22, width: w - 12, height: 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        for y: CGFloat in [0, 100] {
            NSColor.sea.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: y, width: bounds.width, height: 88), xRadius: 12, yRadius: 12).fill()
            NSColor.separatorColor.setFill()
            for column in 1...3 {
                NSRect(x: floor(CGFloat(column) * bounds.width / 4), y: y + 20, width: 1, height: 48).fill()
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { readings.clients?.count ?? 0 }

    func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? {
        guard let client = readings.clients?[row] else { return nil }
        return column == tableView.tableColumns.first ? client.name : client.address
    }
}
