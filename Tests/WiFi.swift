import AppKit
import WebKit

extension Checks {
    static func testWiFiSite() {
        let site = WiFiSite.device
        assert(site.home(secure: false).absoluteString == "http://192.168.0.1/")
        assert(site.home(secure: true).absoluteString == "https://192.168.0.1/")
        assert(site.allows(URL(string: "http://192.168.0.1:80/home#/status"), secure: false))
        assert(site.allows(URL(string: "https://192.168.0.1:443/login"), secure: false))
        assert(!site.allows(site.home(secure: false), secure: true))
        for url in ["https://192.168.0.1.example.org/", "http://192.168.0.10/", "http://192.168.0.1:8080/",
                    "http://user@192.168.0.1/", "file:///tmp/", "data:text/plain,test", "ftp://192.168.0.1/"] {
            assert(!site.allows(URL(string: url), secure: false))
        }
        assert(!Section.wifi.isSkill && !Section.wifi.isPort)

        var latest = WiFiReadings(metrics: ["used": "1 GB", "online": "1"])
        latest.include(WiFiReadings(clients: [.init(name: "Mock", address: "192.168.0.2")]))
        assert(latest.metrics == ["used": "1 GB"] && latest.clients?.count == 1)
        latest.include(WiFiReadings(metrics: ["online": "0"]))
        assert(latest.clients == nil && latest.metrics["online"] == "0")
        latest.include(WiFiReadings(login: true))
        assert(!latest.hasData)
        latest.include(WiFiReadings())
        assert(latest.login)
    }

    @MainActor static func testWiFiSession() async throws {
        let args = CommandLine.arguments
        guard args.count == 5, let port = Int(args[2]), (1024...65535).contains(port),
              let profile = UUID(uuidString: args[3]), profile != WiFiSite.device.profile else {
            throw Problem("Invalid loopback fixture")
        }
        _ = NSApplication.shared
        let site = WiFiSite(host: "127.0.0.1", port: port, profile: profile)
        let panel = WiFiPanel(site: site)
        panel.openPanel()
        assert(panel.webView == nil)
        panel.isHidden = false
        panel.frame = NSRect(x: 0, y: 0, width: 638, height: 620)
        panel.refresh()
        assert(panel.webView == nil)
        func wait(_ message: String, until ready: () -> Bool) async throws {
            for _ in 0..<150 {
                if ready() { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw Problem(message)
        }
        func verifyPage(_ expected: String) async throws {
            guard let page = panel.webView else { throw Problem("No panel") }
            let login = expected == "first"
            try await wait("Missing readings on \(expected)") {
                !page.isLoading && page.title == expected && (login ? panel.readings.login : panel.readings.hasData)
            }
            assert(page.isHidden != login)
            if login {
                assert(!panel.readings.hasData)
            } else {
                assert(panel.readings.metrics == [
                    "battery": "76%", "signal": "-94 dBm", "carrier": "中国移动", "network": "TD-LTE",
                    "state": "已连接", "used": "1.6 GB", "remaining": "8.4 GB", "down": "128 KB/s",
                    "up": "24 KB/s", "online": "2", "sms": "1"
                ])
            }
        }
        func visit(_ expected: String) async throws {
            panel.openPanel()
            guard let page = panel.webView else { throw Problem("No panel") }
            panel.layoutSubtreeIfNeeded()
            assert(panel.bounds.contains(page.frame) && page.frame.height > 400)
            let store = page.configuration.websiteDataStore
            assert(store.identifier == profile && store.isPersistent)
            try await verifyPage(expected)
        }
        try await visit(args[4])
        if args[4] == "first" {
            guard let page = panel.webView else { throw Problem("No panel") }
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("empty")))
            try await wait("Missing fallback on an unknown page") {
                panel.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("未识别") }
            }
            assert(!page.isHidden && !panel.readings.hasData)
            panel.refresh()
            try await verifyPage("returning")
        }
        panel.closePanel()
        assert(panel.webView == nil && !panel.readings.hasData)
        try await visit("returning")
        if args[4] == "returning" {
            guard let page = panel.webView else { throw Problem("No panel") }
            try await page.evaluateJavaScript("setTimeout(() => document.getElementById('speed').innerText = '2.5 MB/s', 100)")
            try await wait("Speed did not refresh") { panel.readings.metrics["down"] == "2.5 MB/s" }
            panel.togglePage()
            assert(!page.isHidden)
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("devices")))
            try await wait("No client list") { panel.readings.clients != nil }
            panel.togglePage()
            assert(page.isHidden && panel.readings.metrics["battery"] == "76%")
            assert(panel.readings.clients == [
                .init(name: "测试电脑", address: "192.168.0.2"), .init(name: "Phone", address: "192.168.0.3")
            ])
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("summary")))
            try await wait("Missing readings on combined page") { panel.readings.metrics["down"] == "128 KB/s" }
            assert(panel.readings.clients?.count == 2 && panel.readings.metrics["online"] == "2")
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("login")))
            try await verifyPage("first")
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("settings")))
            try await wait("Missing MF20 status menu hint") {
                panel.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("面板接口区") }
            }
            assert(!page.isHidden && !panel.readings.hasData)
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("panel")))
            try await wait("MF20 overview stayed empty") { panel.readings.hasData }
            assert(page.isHidden && !panel.readings.login)
            assert(panel.readings.metrics == [
                "battery": "62%", "signal": "-103 dBm", "carrier": "中国联通", "network": "LTE",
                "online": "3", "band": "Band 3", "charging": "未充电", "mobile": "启用", "uptime": "2 天 3 小时"
            ])
            try await page.evaluateJavaScript("document.getElementById('level').innerText = '63'")
            try await wait("MF20 hidden page stopped updating") { panel.readings.metrics["battery"] == "63%" }
            let overview = panel.subviews.compactMap { $0 as? WiFiOverview }.first
            let values = overview?.subviews.compactMap { ($0 as? NSTextField)?.stringValue } ?? []
            assert(overview?.isHidden == false && values.contains("63%") && values.contains("Band 3"))
            page.load(URLRequest(url: site.home(secure: false).appendingPathComponent("login")))
            try await verifyPage("first")
            assert(panel.readings.hasPanel != true)
            print("MF20 overview and refresh passed")
            await panel.clearSession()
            assert(panel.webView == nil)
            try await visit("first")
            await panel.clearSession()
        }
        print("WebKit fixture passed (\(args[4]))")
    }
}
