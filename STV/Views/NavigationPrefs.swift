import SwiftUI

/// 侧栏 / 导航偏好：位置（自动 / 底部标签 / 左侧栏）、是否收起、展开宽度。
/// 全部落在 UserDefaults，重启后原样恢复；宽度在拖动过程中只更新内存，松手才落盘。
@MainActor
final class NavPrefsStore: ObservableObject {
    static let shared = NavPrefsStore()

    enum Position: String, CaseIterable, Identifiable {
        case auto, tabs, sidebar
        var id: String { rawValue }
        var title: String {
            switch self {
            case .auto: return "自动"
            case .tabs: return "底部导航"
            case .sidebar: return "左侧栏"
            }
        }
        var subtitle: String {
            switch self {
            case .auto: return "手机底部胶囊，宽屏左侧栏"
            case .tabs: return "任何尺寸都用底部悬浮胶囊"
            case .sidebar: return "优先左侧栏，手机上收成可展开抽屉"
            }
        }
    }

    static let positionKey = "stv.nav.position"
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

    @Published var position: Position {
        didSet { UserDefaults.standard.set(position.rawValue, forKey: Self.positionKey) }
    }
    @Published var collapsed: Bool {
        didSet { UserDefaults.standard.set(collapsed, forKey: Self.collapsedKey) }
    }
    @Published var width: CGFloat

    private init() {
        let d = UserDefaults.standard
        position = d.string(forKey: Self.positionKey).flatMap(Position.init(rawValue:)) ?? .auto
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

/// 设置 - 外观与主题 - 导航设置。
struct NavSettingsView: View {
    @ObservedObject private var nav = NavPrefsStore.shared
    @Environment(\.layoutMetrics) private var layout

    private var viewport: CGFloat { max(layout.width, 320) }
    private var upper: CGFloat { NavPrefsStore.upperBound(viewportWidth: viewport) }
    private var percent: Int {
        Int((nav.effectiveWidth(viewportWidth: viewport) / max(viewport, 1) * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("导航位置")
                    .font(.stv(13, weight: .semibold))
                    .foregroundStyle(STVTheme.textSecondary)
                ForEach(NavPrefsStore.Position.allCases) { option in
                    Button {
                        DS.tick()
                        withAnimation(DS.motion(DS.select, reduce: false)) { nav.position = option }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                    .font(.stv(15, weight: .medium))
                                    .foregroundStyle(STVTheme.textPrimary)
                                Text(option.subtitle)
                                    .font(.stv(11))
                                    .foregroundStyle(STVTheme.textTertiary)
                            }
                            Spacer(minLength: 0)
                            if nav.position == option {
                                Image(systemName: "checkmark")
                                    .font(.stv(13, weight: .bold))
                                    .foregroundStyle(STVTheme.accentPrimary)
                            }
                        }
                        .padding(.vertical, 9)
                        .padding(.horizontal, 12)
                        .background(nav.position == option ? STVTheme.accentSoft : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("侧栏宽度")
                        .font(.stv(14, weight: .medium))
                        .foregroundStyle(STVTheme.textPrimary)
                    Spacer(minLength: 0)
                    Text("\(Int(nav.effectiveWidth(viewportWidth: viewport))) pt · \(percent)%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(STVTheme.textTertiary)
                }
                Slider(value: Binding(
                    get: { Double(nav.effectiveWidth(viewportWidth: viewport)) },
                    set: { nav.width = CGFloat($0) }
                ), in: Double(NavPrefsStore.minWidth)...Double(upper)) { editing in
                    if !editing { nav.persistWidth() }
                }
                .tint(STVTheme.accentPrimary)
                HStack {
                    Text("仅左侧栏展开时生效").font(.stv(11)).foregroundStyle(STVTheme.textTertiary)
                    Spacer(minLength: 0)
                    Button {
                        DS.tick()
                        nav.resetWidth()
                    } label: {
                        Text("恢复默认")
                            .font(.stv(12, weight: .semibold))
                            .foregroundStyle(STVTheme.accentPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))

            Text("提示：宽屏下拖动侧栏右边缘的分隔条也能实时调宽；收起后只留图标窄栏，手机上则收进左上角的展开按钮。")
                .font(.stv(11))
                .foregroundStyle(STVTheme.textTertiary)
                .padding(.horizontal, 2)
        }
        .padding(16)
    }
}
