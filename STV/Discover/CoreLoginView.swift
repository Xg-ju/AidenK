import SwiftUI
import WebKit

/// 抖音登录：在内嵌 WKWebView 里走抖音网页登录，登录完把 douyin.com 的 Cookie
/// 交给本地内核（`POST /api/v1/auth/douyin/import`），之后所有请求都用这个账号。
struct CoreLoginSheet: View {
    let platform: DiscoverPlatform

    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser: CookieBrowser
    @State private var busy = false
    @State private var error: String?
    @State private var account: String?

    init(platform: DiscoverPlatform) {
        self.platform = platform
        _browser = StateObject(wrappedValue: CookieBrowser(url: CoreLoginSheet.loginURL(for: platform.mode)))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                CookieWebView(browser: browser)
                    .ignoresSafeArea(edges: .bottom)

                if browser.loading {
                    ProgressView().tint(STVTheme.accent).padding(.bottom, 120)
                }

                VStack(spacing: 10) {
                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(STVTheme.accentWarm)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        signIn()
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(STVTheme.onAccent) }
                            Text(busy ? "正在导入登录…" : "我已登录，导入 \(platform.name)")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(STVTheme.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(STVTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)

                    Text("只取 douyin.com 的登录 Cookie，存在本机内核里，不上传。")
                        .font(.caption2)
                        .foregroundStyle(STVTheme.tertiary)
                }
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(16)
            }
            .background(STVTheme.bg.ignoresSafeArea())
            .navigationTitle("登录\(platform.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onChange(of: account) { new in
                if new != nil { dismiss() }
            }
        }
    }

    static func loginURL(for mode: String) -> URL {
        // 抖音网页登录页；人人视频走的是内核自己的 token，不需要这里。
        URL(string: mode == "douyin" ? "https://www.douyin.com/" : "https://www.douyin.com/")!
    }

    private func signIn() {
        busy = true
        error = nil
        Task {
            let header = await browser.cookieHeader(hostSuffix: "douyin.com")
            guard !header.isEmpty else {
                await MainActor.run {
                    busy = false
                    error = "还没拿到登录 Cookie，先在页面里登录抖音。"
                }
                return
            }
            do {
                let state = try await CoreModeClient.shared.importCookies(platform.mode, cookieHeader: header)
                await MainActor.run {
                    busy = false
                    if state.signedIn ?? false {
                        account = state.account ?? "已登录"
                    } else {
                        error = "内核没认出这份 Cookie，请确认登录的是抖音主站。"
                    }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}

/// 一个轻量的 WKWebView 宿主：登录用，顺便读 Cookie。
final class CookieBrowser: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    @Published var loading = false
    @Published var lastError: String?

    init(url: URL) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        loading = true
        webView.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        lastError = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false
        lastError = error.localizedDescription
    }

    func cookieHeader(hostSuffix: String) async -> String {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
        let mine = cookies.filter { $0.domain.lowercased().contains(hostSuffix) || hostSuffix.contains($0.domain.lowercased()) }
        return mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }
}

struct CookieWebView: UIViewRepresentable {
    @ObservedObject var browser: CookieBrowser

    func makeUIView(context: Context) -> WKWebView { browser.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
