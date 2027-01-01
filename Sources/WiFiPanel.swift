import AppKit
import WebKit

struct WiFiSite {
    static let device = WiFiSite(host: "192.168.0.1", port: nil,
                                 profile: UUID(uuidString: "9482680B-3C19-45DB-8D82-4F2914658C15")!)
    let host: String
    let port: Int?
    let profile: UUID

    func home(secure: Bool) -> URL {
        var parts = URLComponents()
        parts.scheme = secure ? "https" : "http"
        parts.host = host
        parts.port = port
        parts.path = "/"
        return parts.url!
    }

    func allows(_ url: URL?, secure: Bool) -> Bool {
        guard let url, url.host == host, url.user == nil,
              url.scheme == "https" || (!secure && url.scheme == "http") else { return false }
        let standard = url.scheme == "https" ? 443 : 80
        return (url.port ?? standard) == (port ?? standard)
    }
}

final class WiFiPanel: NSView, WKNavigationDelegate {
    override var isFlipped: Bool { true }
    private let site: WiFiSite
    private lazy var store = WKWebsiteDataStore(forIdentifier: site.profile)
    private(set) var webView: WKWebView?
    private let heading = label("随身 Wi-Fi", 25, .bold)
    private let status = label("", 13, .regular, .secondaryLabelColor)
    private let clear = NSButton(title: "清除登录状态…", target: nil, action: nil)
    private let close = NSButton(title: "关闭面板", target: nil, action: nil)
    private let reload = NSButton()
    private let icon = NSImageView()
    private let name = label("惠普随身 Wi-Fi", 21, .semibold)
    private let note = label("确认已连接到你的随身 Wi-Fi。其他网络也可能使用相同的地址。", 13, .regular, .secondaryLabelColor)
    private let scheme = NSSegmentedControl(labels: ["HTTP", "HTTPS"], trackingMode: .selectOne, target: nil, action: nil)
    private let open = NSButton(title: "打开控制面板", target: nil, action: nil)
    private let session = label("首次请在设备网页登录。若设备允许保持登录，下次打开可继续使用。", 12, .regular, .secondaryLabelColor)
    private var secure: Bool { scheme.selectedSegment == 1 }

    init(site: WiFiSite = .device) {
        self.site = site
        super.init(frame: .zero)
        isHidden = true
        for item in [heading, status, clear, close, reload, icon, name, note, scheme, open, session] { addSubview(item) }
        for field in [name, note, session] { field.alignment = .center }
        icon.image = symbol("wifi.router", size: 52)
        icon.contentTintColor = .sea
        icon.setAccessibilityElement(false)
        scheme.selectedSegment = 0
        scheme.setAccessibilityLabel("连接协议")
        scheme.target = self
        scheme.action = #selector(showAddress)
        open.controlSize = .large
        open.bezelColor = .sea
        reload.bezelStyle = .circular
        reload.image = symbol("arrow.clockwise")
        reload.toolTip = "重新打开设备首页  ⌘R"
        reload.setAccessibilityLabel("重新打开设备首页")
        for (button, action) in [(open, #selector(openPanel)), (reload, #selector(refresh)),
                                 (close, #selector(closePanel)), (clear, #selector(confirmClear))] {
            button.target = self
            button.action = action
        }
        closePanel()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width, y = bounds.midY + 26
        heading.frame = NSRect(x: 6, y: 44, width: w - 310, height: 36)
        status.frame = NSRect(x: 7, y: 84, width: w - 12, height: 23)
        clear.frame = NSRect(x: w - 132, y: 46, width: 132, height: 30)
        close.frame = NSRect(x: w - 236, y: 46, width: 98, height: 30)
        reload.frame = NSRect(x: w - 281, y: 44, width: 34, height: 34)
        icon.frame = NSRect(x: 0, y: y - 140, width: w, height: 72)
        name.frame = NSRect(x: 0, y: y - 56, width: w, height: 30)
        note.frame = NSRect(x: 0, y: y - 18, width: w, height: 22)
        scheme.frame = NSRect(x: w / 2 - 80, y: y + 24, width: 160, height: 28)
        open.frame = NSRect(x: w / 2 - 84, y: y + 62, width: 168, height: 40)
        session.frame = NSRect(x: 0, y: y + 120, width: w, height: 22)
        webView?.frame = NSRect(x: 0, y: 116, width: w, height: max(0, bounds.height - 132))
    }

    @objc private func showAddress() {
        showStatus(secure ? "HTTPS" : "HTTP 未加密，仅在可信网络使用")
    }

    private func showStatus(_ text: String, error: Bool = false) {
        status.stringValue = "\(site.host)   ·   \(text)"
        status.textColor = error ? .systemRed : .secondaryLabelColor
    }

    private func displayPage(_ active: Bool) {
        for item in [icon, name, note, scheme, open, session] { item.isHidden = active }
        close.isHidden = !active
        reload.isHidden = !active
        needsLayout = true
    }

    @objc func openPanel() {
        guard !isHidden, webView == nil, open.isEnabled else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let page = WKWebView(frame: .zero, configuration: config)
        page.navigationDelegate = self
        page.allowsLinkPreview = false
        webView = page
        addSubview(page)
        displayPage(true)
        refresh()
    }

    @objc func refresh() {
        guard let webView else { return }
        showStatus("正在载入设备首页…")
        // A fresh GET avoids resubmitting a form from the panel.
        webView.load(URLRequest(url: site.home(secure: secure), cachePolicy: .reloadIgnoringLocalCacheData,
                                timeoutInterval: 15))
    }

    @objc func closePanel() {
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        displayPage(false)
        showAddress()
    }

    @objc private func confirmClear() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "清除本机的面板登录状态？"
        alert.informativeText = "将关闭面板并清除 DevScope 为此设备保留的网站数据。下次可能需要重新登录。设备设置不会改变。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清除").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertSecondButtonReturn { Task { await self?.clearSession() } }
        }
    }

    func clearSession() async {
        closePanel()
        clear.isEnabled = false
        open.isEnabled = false
        scheme.isEnabled = false
        showStatus("正在清除本机网站数据…")
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        clear.isEnabled = true
        open.isEnabled = true
        scheme.isEnabled = true
        showStatus("本机登录状态已清除")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let destination = action.request.url
        if action.targetFrame?.isMainFrame == false, destination == URL(string: "about:blank") { return .allow }
        guard action.targetFrame != nil, !action.shouldPerformDownload,
              site.allows(destination, secure: secure) else {
            showStatus("已拦截设备面板以外的导航或下载", error: true)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.scheme == "https" { scheme.selectedSegment = 1 }
        showStatus(secure ? "设备网页已载入   ·   HTTPS" : "设备网页已载入   ·   HTTP 未加密")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        if (error as? URLError)?.code == .cancelled { return }
        closePanel()
        showStatus(secure ? "HTTPS 连接失败，请检查设备连接和证书是否有效。" : "连接失败，请确认已连接随身 Wi-Fi 并检查协议。", error: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        closePanel()
        showStatus("网页已停止运行，请重新打开面板。", error: true)
    }
}
