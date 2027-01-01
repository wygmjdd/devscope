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
        func visit(_ expected: String) async throws {
            panel.openPanel()
            guard let page = panel.webView else { throw Problem("No panel") }
            panel.layoutSubtreeIfNeeded()
            assert(panel.bounds.contains(page.frame) && page.frame.height > 400)
            let store = page.configuration.websiteDataStore
            assert(store.identifier == profile && store.isPersistent)
            for _ in 0..<150 {
                if !page.isLoading && page.title == expected { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw Problem("Expected \(expected), got \(page.title ?? "no title")")
        }
        try await visit(args[4])
        panel.closePanel()
        assert(panel.webView == nil)
        try await visit("returning")
        if args[4] == "returning" {
            await panel.clearSession()
            assert(panel.webView == nil)
            try await visit("first")
            await panel.clearSession()
        }
        print("WebKit fixture passed (\(args[4]))")
    }
}
