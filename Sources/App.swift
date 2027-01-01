import AppKit

@main @MainActor final class App: NSObject, NSApplicationDelegate {
    let dashboard = Dashboard()
    var window: NSWindow!

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let child = NSMenu(title: title)
            let item = NSMenuItem()
            main.addItem(item)
            item.submenu = child
            return child
        }
        let app = menu("DevScope")
        app.addItem(withTitle: "关于 DevScope", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 DevScope", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 DevScope", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = menu("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let view = menu("显示")
        for (title, action, key) in [
            ("全部端口", #selector(Dashboard.showPorts), "1"), ("全部 Skills", #selector(Dashboard.showSkills), "2"),
            ("随身 Wi-Fi", #selector(Dashboard.showWiFi), "3"),
            ("搜索", #selector(Dashboard.find), "f"), ("刷新", #selector(Dashboard.refresh), "r"),
            ("复制地址或在访达中显示", #selector(Dashboard.actOnSelection), "\r")
        ] { view.addItem(withTitle: title, action: action, keyEquivalent: key).target = dashboard }
        let windows = menu("窗口")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
        window = NSWindow(contentRect: dashboard.view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable,
            .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "DevScope"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .textBackgroundColor
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 890, height: 620)
        window.contentViewController = dashboard
        window.center()
        window.setFrameAutosaveName("DevScope")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(dashboard.table)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard dashboard.updating || dashboard.stopping else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = dashboard.stopping ? "正在停止服务，请稍后退出。" : "正在更新 Skill，请在更新结束后退出。"
        alert.runModal()
        window.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }
}
