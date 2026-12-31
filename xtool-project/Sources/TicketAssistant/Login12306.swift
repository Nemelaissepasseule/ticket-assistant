import SwiftUI
import WebKit

/// 12306 官方登录：WKWebView 打开官方登录页，用户自己输入账号密码/扫码。
/// 凭据只在 12306 官方页面内输入，不经过本 App、不存储密码；
/// 登录后把 12306 Cookie 同步到 HTTPCookieStorage.shared，原生查询自动带登录态。
@MainActor
final class Login12306: ObservableObject {
    static let shared = Login12306()
    @Published private(set) var loggedIn = false
    @Published private(set) var checking = false

    /// 用官方 checkUser 接口确认登录态
    func refreshStatus() async {
        checking = true; defer { checking = false }
        var req = URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/login/checkUser")!)
        req.httpMethod = "POST"
        req.httpBody = "_json_att=".data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = .shared
        guard let (data, _) = try? await URLSession(configuration: cfg).data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any] else { return }
        loggedIn = (payload["flag"] as? Bool) == true
    }

    /// 把 WKWebView 的 12306 Cookie 同步给原生请求
    func syncCookies(from store: WKHTTPCookieStore) async {
        let cookies = await store.allCookies()
        for c in cookies where c.domain.contains("12306.cn") {
            HTTPCookieStorage.shared.setCookie(c)
        }
        await refreshStatus()
    }

    func logout() async {
        for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.contains("12306.cn") {
            HTTPCookieStorage.shared.deleteCookie(c)
        }
        let dataStore = WKWebsiteDataStore.default()
        let records = await dataStore.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let targets = records.filter { $0.displayName.contains("12306") }
        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets)
        loggedIn = false
    }
}

struct Login12306View: UIViewRepresentable {
    @Environment(\.dismiss) var dismiss
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
        // 先把已有 Cookie 注入，再打开官方登录页
        let store = cfg.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.contains("12306.cn") {
            group.enter()
            store.setCookie(c) { group.leave() }
        }
        group.notify(queue: .main) {
            web.load(URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/resources/login.html")!))
        }
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: Login12306View
        init(parent: Login12306View) { self.parent = parent }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            // 每次页面加载完同步 Cookie 并检测登录态，登录成功自动关闭
            Task { @MainActor in
                await Login12306.shared.syncCookies(from: web.configuration.websiteDataStore.httpCookieStore)
                if Login12306.shared.loggedIn { parent.dismiss() }
            }
        }
    }
}

struct Login12306Sheet: View {
    var body: some View {
        NavigationStack {
            Login12306View()
                .navigationTitle("12306 官方登录")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { /* 由外层 sheet 关闭 */ }
                            .hidden()
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Text("在 12306 官方页面登录，账号密码不经过本 App、不存储。登录成功后自动返回，查询将带登录态。")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
        }
    }
}
