import AppKit

@MainActor final class Dashboard: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let library = SkillLibrary(home: FileManager.default.homeDirectoryForCurrentUser)
    let sidebar = NSVisualEffectView()
    let logo = NSImageView()
    let brand = label("DevScope", 20, .bold)
    let services = label("本机与设备", 12, .semibold, .secondaryLabelColor)
    let tools = label("技能库", 12, .semibold, .secondaryLabelColor)
    let navigation = Section.allCases.map { _ in NavigationButton() }
    private let lists = Canvas()
    private let wifi = WiFiPanel()
    let auto = NSButton(checkboxWithTitle: "每 10 秒刷新端口", target: nil, action: nil)
    let heading = label("", 25, .bold)
    let summary = label("", 13, .regular, .secondaryLabelColor)
    let search = NSSearchField()
    let reload = NSButton()
    let check = NSButton()
    let batch = NSButton()
    let header = ListCell(header: true)
    let scroll = NSScrollView()
    let table = NSTableView()
    let empty = label("", 15, .medium, .secondaryLabelColor)
    let footer = label("", 12, .regular, .secondaryLabelColor)
    let hint = label("", 12, .regular, .secondaryLabelColor)
    private let progressBar = NSProgressIndicator()
    private let details = NSButton()
    private let logPane = NSTextView.scrollableTextView()
    private var log: NSTextView { logPane.documentView as! NSTextView }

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
    private var progress = SkillProgress()
    private var started = Date()
    private var elapsedTimer: Timer?
    private(set) var updating = false
    private var checking = false
    private(set) var stopping = false
    private var portMessage: String?
    private var busy: Bool { updating || checking || stopping }
    private var candidates: [Skill] {
        skills.filter { $0.kind == .managed && results[$0.key]?.current != true }
    }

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
        batch.title = "批量更新"
        batch.bezelStyle = .rounded
        batch.target = self
        batch.action = #selector(requestBatch)
        batch.toolTip = "选择当前列表中支持更新的 Skill"
        empty.alignment = .center
        hint.alignment = .right
        progressBar.controlSize = .small
        progressBar.maxValue = 1
        progressBar.setAccessibilityLabel("Skill 操作进度")
        details.bezelStyle = .rounded
        details.setButtonType(.toggle)
        details.title = "详情"
        details.alternateTitle = "收起"
        details.setAccessibilityLabel("Skill 执行详情")
        details.image = symbol("terminal", size: 13)
        details.imagePosition = .imageLeading
        details.toolTip = "查看本次命令、执行进度和每项结果"
        details.target = self
        details.action = #selector(toggleDetails)
        logPane.borderType = .bezelBorder
        log.isEditable = false
        log.isRichText = false
        log.textContainerInset = NSSize(width: 8, height: 8)
        log.setAccessibilityLabel("Skill 执行详情")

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
        for v in [lists, wifi, sidebar, logo, brand, services, tools, auto] { view.addSubview(v) }
        for v in [heading, summary, search, reload, check, batch, header, scroll, empty, footer, hint,
                  progressBar, details, logPane] { lists.addSubview(v) }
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
        lists.frame = view.bounds
        wifi.frame = NSRect(x: edge, y: 0, width: width, height: height)
        sidebar.frame = NSRect(x: 0, y: 0, width: 202, height: height)
        logo.frame = NSRect(x: 13, y: 45, width: 46, height: 46)
        brand.frame = NSRect(x: 64, y: 55, width: 128, height: 30)
        services.frame = NSRect(x: 24, y: 100, width: 146, height: 18)
        tools.frame = NSRect(x: 24, y: 356, width: 146, height: 18)
        for (i, button) in navigation.enumerated() {
            button.frame = NSRect(x: 12, y: CGFloat(124 + i * 36 + (i >= Section.skills.rawValue ? 40 : 0)),
                                  width: 178, height: 34)
        }
        auto.frame = NSRect(x: 21, y: height - 43, width: 170, height: 26)
        heading.frame = NSRect(x: edge + 6, y: 44, width: width - 490, height: 36)
        summary.frame = NSRect(x: edge + 7, y: 84, width: width - 10, height: 23)
        reload.frame = NSRect(x: right - 38, y: 44, width: 34, height: 34)
        search.frame = NSRect(x: right - 267, y: 46, width: 218, height: 30)
        check.frame = NSRect(x: right - 474, y: 46, width: 96, height: 30)
        batch.frame = NSRect(x: right - 372, y: 46, width: 96, height: 30)
        let logHeight: CGFloat = logPane.isHidden ? 0 : min(210, height * 0.3)
        scroll.frame = NSRect(x: edge, y: 151, width: width, height: height - 198 - logHeight)
        logPane.frame = NSRect(x: edge, y: scroll.frame.maxY, width: width, height: logHeight)
        header.frame = NSRect(x: edge, y: 119, width: scroll.contentSize.width, height: 32)
        table.tableColumns.first?.width = scroll.contentSize.width
        empty.frame = NSRect(x: edge, y: scroll.frame.midY - 15, width: width, height: 32)
        let inset: CGFloat = progressBar.isHidden ? 7 : 126
        progressBar.frame = NSRect(x: edge + 7, y: height - 29, width: 105, height: 14)
        details.frame = NSRect(x: right - 92, y: height - 37, width: 92, height: 30)
        footer.frame = NSRect(x: edge + inset, y: height - 33, width: width - inset - (details.isHidden ? 172 : 100), height: 22)
        hint.frame = NSRect(x: right - 172, y: height - 33, width: 166, height: 22)
    }

    @objc func choose(_ sender: NSButton) {
        if let destination = Section(rawValue: sender.tag) { select(destination) }
    }
    @objc func showPorts() { select(.ports) }
    @objc func showSkills() { select(.skills) }
    @objc func showWiFi() { select(.wifi) }
    @objc func find() { if wifi.isHidden { view.window?.makeFirstResponder(search) } }
    @objc private func toggleDetails() {
        updateFooter()
        if !logPane.isHidden {
            view.layoutSubtreeIfNeeded()
            log.scrollToEndOfDocument(nil)
        }
    }

    func select(_ destination: Section) {
        for (i, button) in navigation.enumerated() {
            button.state = i == destination.rawValue ? .on : .off
        }
        lists.isHidden = destination == .wifi
        if destination == .wifi {
            wifi.isHidden = false
            return
        }
        if !wifi.isHidden {
            wifi.closePanel()
            wifi.isHidden = true
            view.window?.makeFirstResponder(table)
        }
        if destination.isSkill != section.isSkill { search.stringValue = "" }
        section = destination
        let isSkill = section.isSkill
        heading.stringValue = section.item.title
        header.setHeader(skills: isSkill)
        check.isHidden = ![.skills, .managed].contains(section)
        batch.isHidden = check.isHidden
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

    @objc private func showElapsedTime() {
        guard section.isSkill, updating || checking else { return }
        footer.stringValue = "\(Int(-started.timeIntervalSinceNow)) 秒   ·   \(progress.message)"
        footer.toolTip = footer.stringValue
    }

    private func updateFooter() {
        reload.isEnabled = section.isSkill ? !busy && !reading : !scanning && !stopping
        batch.isEnabled = !busy && !reading && !candidates.isEmpty
        batch.title = updating ? "更新中…" : "批量更新"
        check.isEnabled = !busy && !reading && catalog.skills.contains(where: { $0.kind == .managed })
        check.title = checking ? "检查中…" : "检查更新"
        let running = section.isSkill && (checking || updating)
        let hasDetails = section.isSkill && !progress.message.isEmpty
        let expanded = hasDetails && details.state == .on
        if progressBar.isHidden == running || details.isHidden == hasDetails || logPane.isHidden == expanded {
            progressBar.isHidden = !running
            details.isHidden = !hasDetails
            logPane.isHidden = !expanded
            hint.isHidden = hasDetails
            view.needsLayout = true
        }
        if running {
            progressBar.isIndeterminate = progress.fraction == nil
            if let fraction = progress.fraction {
                progressBar.stopAnimation(nil)
                progressBar.doubleValue = fraction
            } else { progressBar.startAnimation(nil) }
        } else { progressBar.stopAnimation(nil) }
        footer.textColor = .secondaryLabelColor
        if running {
            showElapsedTime()
        } else if hasDetails {
            footer.stringValue = catalog.warning ?? progress.message
        } else if section.isSkill {
            footer.stringValue = catalog.warning ?? "按实际目录合并重复链接"
        } else if let portError {
            footer.textColor = .systemRed
            footer.stringValue = "刷新失败，\(portError)"
        } else if let portMessage {
            footer.stringValue = portMessage
            footer.textColor = .sea
        } else if let scanned {
            let time = scanned.formatted(date: .omitted, time: .standard)
            footer.stringValue = "\(time) 已刷新   ·   \(snapshot.limited ? "当前用户可见" : "本机")   ·   按协议和端口号计数"
        } else { footer.stringValue = "正在读取端口…" }
        footer.toolTip = footer.stringValue
    }

    @objc func refresh() {
        guard wifi.isHidden else { wifi.refresh(); return }
        if section.isSkill {
            guard !busy else { return }
            results = [:]
            progress = SkillProgress()
            log.string = ""
            readSkills()
        } else { readPorts() }
    }

    @objc func tick() {
        guard auto.state == .on, wifi.isHidden, section.isPort, view.window?.isKeyWindow == true,
              view.window?.occlusionState.contains(.visible) == true else { return }
        readPorts()
    }

    private func readPorts() {
        guard !scanning && !stopping else { return }
        scanning = true
        updateFooter()
        Task {
            do {
                let next = try await Task.detached { try Ports.scan() }.value
                portError = nil
                scanned = Date()
                for s in Section.allCases where s.isPort {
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
            cell.show(skill, result: results[skill.key], busy: busy || reading)
            cell.operation.action = #selector(requestUpdate)
        } else {
            cell.show(ports[row], stopping: busy)
            cell.operation.action = #selector(requestStop)
        }
        cell.operation.target = self
        cell.action.target = self
        cell.action.action = #selector(rowAction)
        return cell
    }

    @objc func doubleClick() { performAction(row: table.clickedRow) }
    @objc func rowAction(_ button: NSButton) { performAction(row: table.row(for: button)) }
    @objc func actOnSelection() { performAction(row: table.selectedRow) }

    private func performAction(row: Int) {
        guard wifi.isHidden else { return }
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

    @objc func requestStop(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard !busy, !section.isSkill, ports.indices.contains(row), let window = view.window else { return }
        let entry = ports[row]
        guard entry.stopRestriction == nil else { return }
        let affected = entry.affected(in: snapshot.rows)
        let list = affected.map { "\($0.endpoint.transport) \($0.endpoint.number)" }.joined(separator: "、")
        let alert = NSAlert()
        alert.messageText = "停止 \(entry.service)？"
        alert.informativeText = "\(entry.stopExplanation)\n\n受影响的端口\n\(list)"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "停止").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn, let self else { return }
            self.stop(entry, affected: affected)
        }
    }

    private func stop(_ entry: Port, affected: [Port]) {
        stopping = true
        portMessage = "正在停止 \(entry.service)…"
        filter()
        Task { [self] in
            do {
                try await Task.detached { try entry.stop(confirmed: affected) }.value
                portMessage = "已停止 \(entry.service)"
            } catch {
                portMessage = nil
                showError("未能确认服务已停止", error.localizedDescription)
            }
            stopping = false
            filter()
            readPorts()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self, !self.stopping else { return }
                self.portMessage = nil
                self.updateFooter()
            }
        }
    }

    @objc func checkUpdates() {
        runSkills(catalog.skills.filter { $0.kind == .managed }, update: false)
    }

    @objc func requestBatch() {
        let selected = candidates
        guard !busy, !reading, !selected.isEmpty, let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = "批量更新 Skills"
        alert.informativeText = "请勾选信任的来源。将先备份所有选中目录和安装记录，再检查并更新。更新会影响共享应用，可能覆盖本地修改。"
        let picker = BatchPicker(skills: selected, confirm: alert.addButton(withTitle: "更新选中项"))
        alert.accessoryView = picker
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.runSkills(picker.indices.map { selected[$0] }, update: true)
            }
        }
    }

    @objc func requestUpdate(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard section.isSkill, skills.indices.contains(row), !busy, !reading, let window = view.window else { return }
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
        guard !busy, !reading, !selected.isEmpty else { return }
        checking = !update
        updating = update
        let target = selected.count == 1 ? selected[0].name : "\(selected.count) 个 Skill"
        started = Date()
        log.string = ""
        progress = SkillProgress()
        progress.message = update ? "准备更新 \(target)" : "正在检查 \(target)"
        appendLog(progress.message)
        elapsedTimer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(showElapsedTime), userInfo: nil, repeats: true)
        filter()
        DispatchQueue.global(qos: .userInitiated).async { [self, library] in
            let outcome = Result {
                try library.run(selected, update: update) { event in
                    DispatchQueue.main.async {
                        if let line = self.progress.receive(event) {
                            self.appendLog(line)
                            if self.section.isSkill { self.updateFooter() }
                        }
                    }
                }
            }
            DispatchQueue.main.async { self.finishSkills(outcome) }
        }
    }

    private func appendLog(_ line: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        let entry = NSAttributedString(string: "\(time)  \(line)\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ])
        let follow = !logPane.isHidden && log.visibleRect.maxY >= log.bounds.maxY - 4
        log.textStorage?.append(entry)
        if follow { log.scrollToEndOfDocument(nil) }
    }

    private func finishSkills(_ outcome: Result<[UpdateResult], Error>) {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        let update = updating
        switch outcome {
        case .success(let response):
            for result in response {
                results[result.name] = result
                appendLog(result.detail)
            }
            if update {
                let updated = response.filter { $0.status == "updated" }.count
                let failed = response.filter { !$0.current }
                let latest = response.count - updated - failed.count
                progress.message = "已更新 \(updated) 个   ·   已是最新 \(latest) 个   ·   未完成 \(failed.count) 个"
                if !failed.isEmpty {
                    let lines = failed.map(\.detail).joined(separator: "\n")
                    showError("\(failed.count) 个 Skill 未完成更新", lines, backups: true)
                }
            } else {
                let changes = response.filter { $0.status == "outdated" }.count
                let other = response.filter { !["outdated", "up_to_date"].contains($0.status) }.count
                progress.message = "已检查 \(response.count) 个   ·   \(changes) 个有更新   ·   \(other) 个未能确认"
            }
        case .failure(let error):
            progress.message = error.localizedDescription
            showError(update ? "更新失败" : "检查失败", progress.message, backups: update)
        }
        appendLog("\(progress.message)   ·   用时 \(Int(-started.timeIntervalSinceNow)) 秒")
        checking = false
        updating = false
        if update { readSkills() }
        filter()
    }

    private func showError(_ title: String, _ detail: String, backups: Bool = false) {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "关闭")
        if backups { alert.addButton(withTitle: "查看备份") }
        alert.beginSheetModal(for: window) { [library] choice in
            if choice == .alertSecondButtonReturn { NSWorkspace.shared.open(library.backupFolder) }
        }
    }
}
