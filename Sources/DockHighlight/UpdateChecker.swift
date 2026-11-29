import AppKit
import Sparkle

@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var checking = false
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let assets: [Asset]
    }

    func check() {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let endpoint = URL(string: "https://api.github.com/repos/TheGodIsDying/FocusGlow/releases/latest")!
                var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                request.setValue("FocusGlow", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let release = try JSONDecoder().decode(Release.self, from: data)
                if release.assets.contains(where: { $0.name == "appcast.xml" }) {
                    controller.checkForUpdates(nil)
                    return
                }
                let tag = release.tag_name
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                guard version.range(of: #"^[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil,
                      let local = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                else { throw URLError(.cannotParseResponse) }
                let newer = version.compare(local, options: .numeric) == .orderedDescending
                present(newer ? "发现新版本" : "没有可用更新",
                        "本机版本为 \(local)，GitHub 最新公开版本为 \(version)。" +
                        (newer ? "此次发布需要从发布页手动安装。" : ""), releasePage: newer)
            } catch {
                present("检查更新失败", error.localizedDescription, releasePage: true)
            }
        }
    }

    private func present(_ title: String, _ message: String, releasePage: Bool) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        if releasePage { alert.addButton(withTitle: "查看发布页") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://github.com/TheGodIsDying/FocusGlow/releases/latest")!)
        }
    }
}
