import SwiftUI

/// 「发现」里的一张平台卡：以后接新平台只往 `all` 里加一条，不改界面结构。
struct DiscoverPlatform: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let detail: String
    let symbol: String
    let tint: Color
    let source: DramaSource
    /// 对应的 MyDouyin 内核模式（`douyin` / `renren`）。
    let mode: String

    static let all: [DiscoverPlatform] = [
        DiscoverPlatform(
            id: "douyin",
            name: "抖音",
            subtitle: "短剧 · 推荐 · 精选 · 直播",
            detail: "内核直连抖音，竖屏短剧与合集都在",
            symbol: "play.rectangle.fill",
            tint: Color(red: 0.98, green: 0.13, blue: 0.32),
            source: .douyin,
            mode: "douyin"
        ),
        DiscoverPlatform(
            id: "renren",
            name: "人人视频",
            subtitle: "美剧 · 英剧 · 韩剧 · 日剧",
            detail: "人人影视的海外剧集片库",
            symbol: "tv.fill",
            tint: Color(red: 0.0, green: 0.66, blue: 1.0),
            source: .renren,
            mode: "renren"
        )
    ]

    static func find(_ id: String) -> DiscoverPlatform? { all.first { $0.id == id } }
}

/// 平台在内核里的实时状态，只用来给卡片点一盏灯，不影响进入。
final class DiscoverStatusStore: ObservableObject {
    enum State: Equatable {
        case unknown
        case ready
        case needsLogin
        case notLinked
        case failed(String)

        var text: String {
            switch self {
            case .unknown: return "检查中"
            case .ready: return "可用"
            case .needsLogin: return "可用 · 登录后更全"
            case .notLinked: return "内核未内置"
            case .failed(let m): return m
            }
        }

        var color: Color {
            switch self {
            case .ready, .needsLogin: return STVTheme.ok
            case .notLinked: return STVTheme.tertiary
            case .failed: return STVTheme.accentWarm
            case .unknown: return STVTheme.tertiary
            }
        }
    }

    @Published private(set) var states: [String: State] = [:]

    func state(_ mode: String) -> State { states[mode] ?? .unknown }

    func refresh() async {
        guard MyDouyinCoreBuiltin.isLinked else {
            for platform in DiscoverPlatform.all { states[platform.mode] = .notLinked }
            return
        }
        do {
            _ = try await MyDouyinCoreRuntime.shared.info()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            for platform in DiscoverPlatform.all { states[platform.mode] = .failed(message) }
            return
        }
        for platform in DiscoverPlatform.all {
            do {
                let info = try await CoreModeClient.shared.modeInfo(platform.mode)
                guard let info else {
                    states[platform.mode] = .failed("内核里没有 \(platform.mode) 模式")
                    continue
                }
                let needsLogin = info.needsLogin ?? false
                let signedIn = info.signedIn ?? false
                states[platform.mode] = (needsLogin && !signedIn) ? .needsLogin : .ready
            } catch {
                states[platform.mode] = .failed("连不上内核")
            }
        }
    }
}
