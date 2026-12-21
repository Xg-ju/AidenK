import SwiftUI

/// 侧栏偏好：是否收起、展开宽度（导航位置已固定为「系统自动」，不再提供切换项）。
/// 全部落在 UserDefaults，重启后原样恢复；宽度在拖动过程中只更新内存，松手才落盘。
@MainActor
final class NavPrefsStore: ObservableObject {
    static let shared = NavPrefsStore()

    static let collapsedKey = "stv.nav.sidebarCollapsed"
    static let widthKey = "stv.nav.sidebarWidth"

    static let minWidth: CGFloat = 150
    static let maxWidth: CGFloat = 320
    static let defaultWidth: CGFloat = 220
    /// 侧栏最多占屏宽的 45%。
    static func upperBound(viewportWidth: CGFloat) -> CGFloat {
        guard viewportWidth > 0 else { return maxWidth }
        return min(maxWidth, max(minWidth, viewportWidth * 0.45))
    }
    static func clamp(_ w: CGFloat, viewportWidth: CGFloat) -> CGFloat {
        min(max(w, minWidth), upperBound(viewportWidth: viewportWidth))
    }

    @Published var collapsed: Bool {
        didSet { UserDefaults.standard.set(collapsed, forKey: Self.collapsedKey) }
    }
    @Published var width: CGFloat

    private init() {
        let d = UserDefaults.standard
        collapsed = d.object(forKey: Self.collapsedKey) as? Bool ?? false
        let saved = d.object(forKey: Self.widthKey) as? Double ?? Double(Self.defaultWidth)
        width = CGFloat(min(max(saved, Double(Self.minWidth)), Double(Self.maxWidth)))
    }

    /// 落盘（拖动结束 / 滑块松手时调用）。
    func persistWidth() {
        UserDefaults.standard.set(Double(width), forKey: Self.widthKey)
    }

    func resetWidth() {
        width = Self.defaultWidth
        persistWidth()
    }

    /// 当前视口内实际可用的展开宽度。
    func effectiveWidth(viewportWidth: CGFloat) -> CGFloat {
        Self.clamp(width, viewportWidth: viewportWidth)
    }
}
