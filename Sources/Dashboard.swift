import AppKit

@MainActor final class Dashboard: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let library = SkillLibrary(home: FileManager.default.homeDirectoryForCurrentUser)
    let sidebar = NSVisualEffectView()
    let logo = NSImageView()
    let brand = label("DevScope", 20, .bold)
    let services = label("本机服务", 12, .semibold, .secondaryLabelColor)
    let tools = label("技能库", 12, .semibold, .secondaryLabelColor)
    let navigation = Section.allCases.map { _ in NavigationButton() }
    let auto = NSButton(checkboxWithTitle: "每 10 秒刷新端口", target: nil, action: nil)
    let heading = label("", 25, .bold)
    let summary = label("", 13, .regular, .secondaryLabelColor)
    let search = NSSearchField()
    let reload = NSButton()
    let check = NSButton()
    let header = ListCell(header: true)
    let scroll = NSScrollView()
    let table = NSTableView()
    let empty = label("", 15, .medium, .secondaryLabelColor)
    let footer = label("", 12, .regular, .secondaryLabelColor)
    let hint = label("", 12, .regular, .secondaryLabelColor)

    private var section: Section = .ports
    private var snapshot = Ports.Snapshot(rows: [], limited: false)
    private var catalog = SkillLibrary.Catalog(skills: [], warning: nil)
    private var ports: [Port] = []
    private var skills: [Skill] = []
    private var scanned: Date?
    private var portError: String?
    private var scanning = false
    private var reading = false
    private var results: [String: UpdateResult] = [:]
    private var skillMessage = ""
    private(set) var updating = false
    private var checking = false
    private var busy: Bool { updating || checking }

    override func loadView() {
        view = Canvas(frame: NSRect(x: 0, y: 0, width: 1070, height: 702))
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        logo.image = NSApp.applicationIconImage
        auto.state = .on
        auto.font = .systemFont(ofSize: 12)
        auto.toolTip = "仅在窗口位于前台并且正在查看端口时刷新"
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.setAccessibilityLabel("搜索当前列表")
        reload.image = symbol("arrow.clockwise")
        reload.toolTip = "刷新当前列表  ⌘R"
        reload.setAccessibilityLabel("刷新当前列表")
        reload.bezelStyle = .circular
        reload.target = self
        reload.action = #selector(refresh)
        check.title = "检查更新"
        check.bezelStyle = .rounded
        check.target = self
        check.action = #selector(checkUpdates)
        empty.alignment = .center
        hint.alignment = .right

        table.addTableColumn(NSTableColumn(identifier: .init("item")))
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(doubleClick)
        table.backgroundColor = .clear
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.automaticallyAdjustsContentInsets = false
        for v in [sidebar, logo, brand, services, tools, auto, heading, summary, search, reload,
                  check, header, scroll, empty, footer, hint] { view.addSubview(v) }
        for (i, button) in navigation.enumerated() {
            button.tag = i
            button.target = self
            button.action = #selector(choose)
            button.isBordered = false
            button.title = ""
            button.setAccessibilityLabel(Section.allCases[i].item.title)
            view.addSubview(button)
        }
        select(.ports)
        readSkills()
        readPorts()
        let timer = Timer.scheduledTimer(timeInterval: 10, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 1
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let height = view.bounds.height
        let edge: CGFloat = 228
        let width = view.bounds.width - edge - 24
        let right = edge + width
        sidebar.frame = NSRect(x: 0, y: 0, width: 202, height: height)
        logo.frame = NSRect(x: 13, y: 45, width: 46, height: 46)
        brand.frame = NSRect(x: 64, y: 55, width: 128, height: 30)
        services.frame = NSRect(x: 24, y: 116, width: 146, height: 18)
        tools.frame = NSRect(x: 24, y: 354, width: 146, height: 18)
        for (i, button) in navigation.enumerated() {
            button.frame = NSRect(x: 12, y: CGFloat(140 + i * 38 + (i >= Section.skills.rawValue ? 48 : 0)),
                                  width: 178, height: 36)
        }
        auto.frame = NSRect(x: 21, y: height - 43, width: 170, height: 26)
        heading.frame = NSRect(x: edge + 6, y: 44, width: width - 390, height: 36)
        summary.frame = NSRect(x: edge + 7, y: 84, width: width - 10, height: 23)
        reload.frame = NSRect(x: right - 38, y: 44, width: 34, height: 34)
        search.frame = NSRect(x: right - 267, y: 46, width: 218, height: 30)
        check.frame = NSRect(x: right - 372, y: 46, width: 96, height: 30)
        scroll.frame = NSRect(x: edge, y: 151, width: width, height: height - 198)
        header.frame = NSRect(x: edge, y: 119, width: scroll.contentSize.width, height: 32)
        table.tableColumns.first?.width = scroll.contentSize.width
        empty.frame = NSRect(x: edge, y: scroll.frame.midY - 15, width: width, height: 32)
        footer.frame = NSRect(x: edge + 7, y: height - 33, width: width - 176, height: 22)
        hint.frame = NSRect(x: right - 172, y: height - 33, width: 166, height: 22)
    }

    @objc func choose(_ sender: NSButton) {
        if let destination = Section(rawValue: sender.tag) { select(destination) }
    }
    @objc func showPorts() { select(.ports) }
    @objc func showSkills() { select(.skills) }
    @objc func find() { view.window?.makeFirstResponder(search) }

    func select(_ destination: Section) {
        if destination.isSkill != section.isSkill { search.stringValue = "" }
        section = destination
        for (i, button) in navigation.enumerated() {
            button.state = i == section.rawValue ? .on : .off
        }
        let isSkill = section.isSkill
        heading.stringValue = section.item.title
        header.setHeader(skills: isSkill)
        check.isHidden = ![.skills, .managed].contains(section)
        search.placeholderString = isSkill ? "搜索名称、来源或说明" : "搜索端口、项目或 PID"
        hint.stringValue = isSkill ? "双击在访达中显示" : "双击复制地址"
        table.rowHeight = isSkill ? 62 : 50
        table.setAccessibilityLabel(section.item.title)
        filter(reset: true)
        if !isSkill, let scanned, Date().timeIntervalSince(scanned) > 10 { readPorts() }
    }

    func controlTextDidChange(_ notification: Notification) { filter(reset: true) }

    private func filter(reset: Bool = false) {
        let query = search.stringValue.trimmingCharacters(in: .whitespaces)
        let selected = ports.indices.contains(table.selectedRow) ? ports[table.selectedRow] : nil
        if section.isSkill {
            skills = catalog.skills.filter { section.matches($0) && (query.isEmpty || $0.details.localizedCaseInsensitiveContains(query)) }
            let managed = skills.filter { $0.kind == .managed }.count
            summary.stringValue = switch section {
            case .skills, .managed: "\(skills.count) 个 Skill   ·   \(managed) 个支持直接更新"
            case .bundled: "\(skills.count) 个内置 Skill   ·   随所属应用更新"
            case .plugins: "\(skills.count) 个插件 Skill   ·   包含缓存，随所属插件更新"
            default: "\(skills.count) 个本地 Skill   ·   由原安装方式维护"
            }
            empty.stringValue = reading ? "正在读取 Skill…" : query.isEmpty ? "暂无 Skill" : "没有匹配的 Skill"
            empty.isHidden = !skills.isEmpty
        } else {
            ports = snapshot.rows.filter { section.matches($0) && (query.isEmpty || $0.details.localizedCaseInsensitiveContains(query)) }
            let endpoints = Set(ports.map(\.endpoint))
            let tcp = endpoints.filter { $0.transport == "TCP" }.count
            let pids = Set(ports.map(\.pid)).count
            summary.stringValue = "\(endpoints.count) 个端口   ·   TCP \(tcp)   ·   UDP \(endpoints.count - tcp)   ·   \(pids) 个进程"
            empty.stringValue = portError ?? (scanning ? "正在读取端口…" : "没有匹配的端口")
            empty.isHidden = !ports.isEmpty
        }
        if reset { table.deselectAll(nil) }
        table.reloadData()
        if reset && table.numberOfRows > 0 { table.scrollRowToVisible(0) }
        if !reset && !section.isSkill, let selected {
            if let index = ports.firstIndex(of: selected) {
                table.selectRowIndexes([index], byExtendingSelection: false)
            } else { table.deselectAll(nil) }
        }
        updateFooter()
    }

    private func updateFooter() {
        reload.isEnabled = section.isSkill ? !busy && !reading : !scanning
        check.isEnabled = !busy && !reading && catalog.skills.contains(where: { $0.kind == .managed })
        check.title = checking ? "检查中…" : "检查更新"
        footer.textColor = .secondaryLabelColor
        if section.isSkill {
            footer.stringValue = catalog.warning ?? (skillMessage.isEmpty ? "按实际目录合并重复链接" : skillMessage)
        } else if let portError {
            footer.textColor = .systemRed
            footer.stringValue = "刷新失败，\(portError)"
        } else if let scanned {
            let time = scanned.formatted(date: .omitted, time: .standard)
            footer.stringValue = "\(time) 已刷新   ·   \(snapshot.limited ? "当前用户可见" : "本机")   ·   按协议和端口号计数"
        } else { footer.stringValue = "正在读取端口…" }
        footer.toolTip = footer.stringValue
    }

    @objc func refresh() {
        if section.isSkill {
            guard !busy else { return }
            results = [:]
            skillMessage = ""
            readSkills()
        } else { readPorts() }
    }

    @objc func tick() {
        guard auto.state == .on, !section.isSkill, view.window?.isKeyWindow == true,
              view.window?.occlusionState.contains(.visible) == true else { return }
        readPorts()
    }

    private func readPorts() {
        guard !scanning else { return }
        scanning = true
        updateFooter()
        Task {
            do {
                let next = try await Task.detached { try Ports.scan() }.value
                portError = nil
                scanned = Date()
                for s in Section.allCases where !s.isSkill {
                    navigation[s.rawValue].count = Set(next.rows.filter(s.matches).map(\.endpoint)).count
                }
                let changed = next.rows != snapshot.rows
                snapshot = next
                scanning = false
                if changed && !section.isSkill { filter() }
            } catch {
                portError = error.localizedDescription
                scanning = false
                if !section.isSkill { filter() }
            }
            updateFooter()
        }
    }

    private func readSkills() {
        guard !reading else { return }
        reading = true
        updateFooter()
        Task {
            catalog = await Task.detached { [library] in library.scan() }.value
            for s in Section.allCases where s.isSkill {
                navigation[s.rawValue].count = catalog.skills.filter(s.matches).count
            }
            reading = false
            if section.isSkill { filter() }
            updateFooter()
        }
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        header.setFrameSize(NSSize(width: table.tableColumns[0].width, height: header.frame.height))
    }

    func numberOfRows(in tableView: NSTableView) -> Int { section.isSkill ? skills.count : ports.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SelectionRow() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: .init("cell"), owner: nil) as? ListCell ?? ListCell()
        if section.isSkill {
            let skill = skills[row]
            cell.show(skill, result: results[skill.key], busy: busy)
            cell.update.target = self
            cell.update.action = #selector(requestUpdate)
        } else { cell.show(ports[row]) }
        cell.action.target = self
        cell.action.action = #selector(rowAction)
        return cell
    }

    @objc func doubleClick() { performAction(row: table.clickedRow) }
    @objc func rowAction(_ button: NSButton) { performAction(row: table.row(for: button)) }
    @objc func actOnSelection() { performAction(row: table.selectedRow) }

    private func performAction(row: Int) {
        if section.isSkill {
            guard skills.indices.contains(row) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([skills[row].folder.appendingPathComponent("SKILL.md")])
        } else {
            guard ports.indices.contains(row) else { return }
            let entry = ports[row]
            let host = entry.addresses.first ?? "*"
            let address = host == "*" ? "127.0.0.1" : host.contains(":") ? "[\(host)]" : host
            let value = address + ":" + String(entry.endpoint.number)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            footer.stringValue = "已复制  " + value
            footer.textColor = .sea
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.updateFooter() }
        }
    }

    @objc func checkUpdates() {
        runSkills(catalog.skills.filter { $0.kind == .managed }, update: false)
    }

    @objc func requestUpdate(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard skills.indices.contains(row), !busy, let window = view.window else { return }
        let skill = skills[row]
        let alert = NSAlert()
        alert.messageText = "更新 \(skill.name)？"
        alert.informativeText = "来源  \(skill.source)\n\n将先备份当前目录和安装记录，再用 skills CLI 更新。共享此目录的应用也会使用新版本。本地修改可能被覆盖，请确认你信任该来源。"
        alert.addButton(withTitle: "更新")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.runSkills([skill], update: true) }
        }
    }

    private func runSkills(_ selected: [Skill], update: Bool) {
        guard !busy, !selected.isEmpty else { return }
        checking = !update
        updating = update
        skillMessage = update ? "正在备份并更新 \(selected[0].name)…" : "正在检查 \(selected.count) 个 Skill…"
        filter()
        Task {
            do {
                let response = try await Task.detached { [library] in try library.run(selected, update: update) }.value
                for result in response { results[result.name] = result }
                if update { skillMessage = "\(response[0].name)  ·  \(response[0].label)  ·  已备份原文件" }
                else {
                    let changes = response.filter { $0.status == "outdated" }.count
                    let other = response.filter { !["outdated", "up_to_date"].contains($0.status) }.count
                    skillMessage = "已检查 \(response.count) 个   ·   \(changes) 个有更新   ·   \(other) 个未能确认"
                }
            } catch {
                skillMessage = error.localizedDescription
                if let window = view.window {
                    let alert = NSAlert()
                    alert.messageText = update ? "更新失败" : "检查失败"
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: "关闭")
                    if update { alert.addButton(withTitle: "查看备份") }
                    alert.beginSheetModal(for: window) { [library] choice in
                        if choice == .alertSecondButtonReturn { NSWorkspace.shared.open(library.backupFolder) }
                    }
                }
            }
            checking = false
            updating = false
            if section.isSkill { filter() }
            if update { readSkills() }
        }
    }
}
