import SwiftUI
import UIKit

// MARK: - 强调色（Accent）

/// 全局强调色的唯一来源：所有「高亮」语义色（`accentPrimary` / `accentOnPrimary` / `accentSoftBackground`）
/// 都从这里取值，不再有任何页面写死黄绿。
///
/// `selectedID == "default"` 表示沿用主题自带的荧光绿 / 橄榄绿（与改造前完全一致），
/// 选中任一预设或自定义颜色后，全站高亮即时跟随。
final class AppAccentStore: ObservableObject {
    static let shared = AppAccentStore()
    static let selectedKey = "stv.accent.selected"
    static let customKey = "stv.accent.custom"
    /// 自定义色块列表（十六进制，按添加顺序）。预设色不落这里。
    static let colorsKey = "stv.accent.customColors"

    struct Preset: Identifiable, Hashable {
        let id: String
        let title: String
        let light: UIColor?
        let dark: UIColor?
    }

    /// 预设色板：第一个是主题默认（nil 表示回落到 `STVTheme.accentBase`）。
    static let presets: [Preset] = [
        Preset(id: "default", title: "荧光绿", light: nil, dark: nil),
        Preset(id: "blue", title: "湖蓝",
               light: UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1),
               dark: UIColor(red: 0.369, green: 0.596, blue: 1.000, alpha: 1)),
        Preset(id: "purple", title: "紫罗兰",
               light: UIColor(red: 0.478, green: 0.302, blue: 0.898, alpha: 1),
               dark: UIColor(red: 0.678, green: 0.541, blue: 1.000, alpha: 1)),
        Preset(id: "pink", title: "桃粉",
               light: UIColor(red: 0.851, green: 0.196, blue: 0.475, alpha: 1),
               dark: UIColor(red: 1.000, green: 0.435, blue: 0.671, alpha: 1)),
        Preset(id: "orange", title: "琥珀",
               light: UIColor(red: 0.851, green: 0.435, blue: 0.043, alpha: 1),
               dark: UIColor(red: 1.000, green: 0.671, blue: 0.259, alpha: 1)),
        Preset(id: "red", title: "赤红",
               light: UIColor(red: 0.812, green: 0.106, blue: 0.145, alpha: 1),
               dark: UIColor(red: 0.937, green: 0.239, blue: 0.271, alpha: 1)),
        Preset(id: "cyan", title: "青蓝",
               light: UIColor(red: 0.000, green: 0.478, blue: 0.600, alpha: 1),
               dark: UIColor(red: 0.365, green: 0.867, blue: 0.949, alpha: 1)),
        Preset(id: "mint", title: "薄荷",
               light: UIColor(red: 0.000, green: 0.510, blue: 0.361, alpha: 1),
               dark: UIColor(red: 0.353, green: 0.882, blue: 0.671, alpha: 1)),
    ]

    /// 供 `STVTheme` 这类非隔离上下文同步读取的生效值；nil = 跟随主题默认。
    nonisolated(unsafe) static var activePair: (light: UIColor, dark: UIColor)?
    /// 强调色之上的前景色（按亮度自动选黑 / 白），nil = 用主题默认。
    nonisolated(unsafe) static var activeOnColor: UIColor?

    @Published private(set) var selectedID: String
    @Published private(set) var customHex: String?
    /// 自定义色块的十六进制值（可增删）；与预设统一样式，只是允许删除。
    @Published private(set) var customColors: [String]

    private init() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: Self.selectedKey) ?? "default"
        let hex = d.string(forKey: Self.customKey)
        self.selectedID = saved
        self.customHex = hex
        var colors = d.stringArray(forKey: Self.colorsKey) ?? []
        // 旧版本只有单张自定义色，升级后补进列表，避免自选色「看起来丢了」。
        if let hex, !colors.contains(hex) { colors.append(hex) }
        self.customColors = colors
        let pair = Self.resolve(id: saved, hex: hex)
        Self.activePair = pair
        Self.activeOnColor = Self.onColor(for: pair)
    }

    /// 是否仍在使用主题自带颜色。
    var isDefault: Bool { Self.resolve(id: selectedID, hex: customHex) == nil }

    /// 当前强调色的展示色（设置页色块用，跟随深浅色）。
    var displayColor: Color {
        if let pair = Self.activePair {
            return Color(UIColor { $0.userInterfaceStyle == .dark ? pair.dark : pair.light })
        }
        return STVTheme.accentBase
    }

    var title: String {
        if selectedID == "custom" { return "自定义色" }
        return Self.presets.first { $0.id == selectedID }?.title ?? "荧光绿"
    }

    /// 预设色块的填充色。
    static func fill(for preset: Preset) -> Color {
        guard let l = preset.light, let d = preset.dark else { return STVTheme.accentBase }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }

    /// 自定义色块的填充色（深色下过暗会自动提亮）。
    static func fill(forHex hex: String) -> Color {
        guard let base = color(fromHex: hex) else { return STVTheme.accentBase }
        let light = base
        let dark = lighten(base)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    func isSelected(hex: String) -> Bool {
        selectedID == "custom" && customHex?.uppercased() == hex.uppercased()
    }

    /// 自定义取色（供系统 ColorPicker 用）；每次选色都作为「新增色块」入库。
    var customColor: Binding<Color> {
        Binding(
            get: {
                guard let hex = self.customHex, let c = Self.color(fromHex: hex) else { return self.displayColor }
                return Color(c)
            },
            set: { self.setCustom($0) }
        )
    }

    // MARK: 变更

    func select(_ id: String) {
        guard Self.presets.contains(where: { $0.id == id }) else { return }
        if selectedID == id, id != "custom" { return }
        selectedID = id
        UserDefaults.standard.set(id, forKey: Self.selectedKey)
        Self.applyFromStores()
    }

    /// 选中某个自定义色块。
    func selectCustom(_ hex: String) {
        guard Self.color(fromHex: hex) != nil else { return }
        if isSelected(hex: hex) { return }
        customHex = hex
        selectedID = "custom"
        let d = UserDefaults.standard
        d.set(hex, forKey: Self.customKey)
        d.set("custom", forKey: Self.selectedKey)
        if !customColors.contains(where: { $0.uppercased() == hex.uppercased() }) {
            customColors.append(hex)
            d.set(customColors, forKey: Self.colorsKey)
        }
        Self.applyFromStores()
    }

    /// 新增一个颜色色块并立即选中（「＋」与彩虹圈取色器都走这里）。
    func setCustom(_ color: Color) {
        guard let hex = Self.hex(UIColor(color)) else { return }
        if !customColors.contains(where: { $0.uppercased() == hex.uppercased() }) {
            customColors.append(hex)
            UserDefaults.standard.set(customColors, forKey: Self.colorsKey)
        }
        customHex = hex
        selectedID = "custom"
        let d = UserDefaults.standard
        d.set(hex, forKey: Self.customKey)
        d.set("custom", forKey: Self.selectedKey)
        Self.applyFromStores()
    }

    /// 从 Hex 字符串新增 / 选中一个颜色（自绘取色弹窗走这里，不依赖 `UIColor(Color)` 的取分量）。
    /// 返回 false 表示 Hex 非法，调用方据此提示。
    @discardableResult
    func addHex(_ raw: String) -> Bool {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, UInt32(s, radix: 16) != nil else { return false }
        let hex = "#" + s.uppercased()
        if isSelected(hex: hex) { return true }
        if !customColors.contains(where: { $0.uppercased() == hex }) {
            customColors.append(hex)
            UserDefaults.standard.set(customColors, forKey: Self.colorsKey)
        }
        customHex = hex
        selectedID = "custom"
        let d = UserDefaults.standard
        d.set(hex, forKey: Self.customKey)
        d.set("custom", forKey: Self.selectedKey)
        Self.applyFromStores()
        return true
    }

    /// 删除一个自定义色块；预设色不可删，正在用的这个被删时回落到默认强调色。
    func deleteCustom(_ hex: String) {
        guard customColors.contains(where: { $0.uppercased() == hex.uppercased() }) else { return }
        customColors.removeAll { $0.uppercased() == hex.uppercased() }
        UserDefaults.standard.set(customColors, forKey: Self.colorsKey)
        if isSelected(hex: hex) {
            if let next = customColors.last {
                selectCustom(next)
                return
            }
            customHex = nil
            UserDefaults.standard.removeObject(forKey: Self.customKey)
            reset()
            return
        }
        Self.applyFromStores()
    }

    /// 恢复默认强调色（回到主题自带黄绿）。
    func reset() {
        selectedID = "default"
        UserDefaults.standard.set("default", forKey: Self.selectedKey)
        Self.applyFromStores()
    }

    func reloadFromDefaults() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: Self.selectedKey) ?? "default"
        if selectedID != saved { selectedID = saved }
        let hex = d.string(forKey: Self.customKey)
        if customHex != hex { customHex = hex }
        var colors = d.stringArray(forKey: Self.colorsKey) ?? []
        // 导入备份可能只带来当前自定义色、没有整份色板：补齐，保证选中色一定在列表里。
        if let hex, !colors.contains(hex) {
            colors.append(hex)
            d.set(colors, forKey: Self.colorsKey)
        }
        if customColors != colors { customColors = colors }
        Self.applyFromStores()
    }

    // MARK: 解析

    private static func applyFromStores() {
        let store = shared
        let pair = resolve(id: store.selectedID, hex: store.customHex)
        activePair = pair
        activeOnColor = onColor(for: pair)
        // 状态栏要按新强调色重刷；用 MainActor 任务，避免从非隔离上下文直接调 MainActor 方法。
        Task { @MainActor in
            StatusBarGate.shared.refreshAppearance(animated: false, reason: "accentChanged")
        }
    }

    static func resolve(id: String, hex: String?) -> (light: UIColor, dark: UIColor)? {
        if id == "custom", let hex, let base = color(fromHex: hex) {
            return (light: base, dark: lighten(base))
        }
        guard let preset = presets.first(where: { $0.id == id }),
              let light = preset.light, let dark = preset.dark else { return nil }
        return (light: light, dark: dark)
    }

    /// 强调色上的前景色：亮度高的底配黑字，亮度低的底配白字。
    static func onColor(for pair: (light: UIColor, dark: UIColor)?) -> UIColor? {
        guard let pair else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        pair.dark.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        return luma > 0.62 ? UIColor(white: 0.05, alpha: 1) : UIColor.white
    }

    /// 深色模式里过暗的自定义色做一次提亮，保证高亮元素仍然可见。
    private static func lighten(_ c: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        guard luma < 0.22 else { return c }
        func up(_ v: CGFloat) -> CGFloat { min(1, v + (1 - v) * 0.35) }
        return UIColor(red: up(r), green: up(g), blue: up(b), alpha: a)
    }

    static func hex(_ color: UIColor) -> String? {
        // 宽色域 / 灰度 / 图案色用 getRed 会失败，先转 sRGB 再取分量，避免「添加颜色」静默失败。
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let srgb = color.cgColor.converted(to: space, intent: .defaultIntent, options: nil),
           let comps = srgb.components, comps.count >= 3 {
            return String(format: "#%02X%02X%02X",
                          Int((min(max(comps[0], 0), 1) * 255).rounded()),
                          Int((min(max(comps[1], 0), 1) * 255).rounded()),
                          Int((min(max(comps[2], 0), 1) * 255).rounded()))
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return String(format: "#%02X%02X%02X",
                      Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    static func color(fromHex hex: String) -> UIColor? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: 1)
    }
}

// MARK: - 全局字号

/// 全局字号倍率：所有 `Font.stv` / `.dsFont` 的文字都乘这一档。
/// 数字、日期等本身用 `monospacedDigit()` 渲染，缩放后仍然对齐。
final class AppTextStore: ObservableObject {
    static let shared = AppTextStore()
    static let scaleKey = "stv.text.scale"

    static let minScale: CGFloat = 0.85
    static let maxScale: CGFloat = 1.30
    /// 档位步进（− / + 按钮）。
    static let stepSize: CGFloat = 0.05

    struct Step: Identifiable, Hashable {
        let id: String
        let title: String
        let value: CGFloat
    }

    /// 快捷档位：小 / 标准 / 大 / 超大。
    static let steps: [Step] = [
        Step(id: "s", title: "小", value: 0.90),
        Step(id: "m", title: "标准", value: 1.00),
        Step(id: "l", title: "大", value: 1.15),
        Step(id: "xl", title: "超大", value: 1.30),
    ]

    /// 供 `Font.stv` 这类非隔离上下文同步读取。
    nonisolated(unsafe) static var scale: CGFloat = 1

    @Published var scaleValue: CGFloat {
        didSet {
            let v = Self.clamp(scaleValue)
            if v != scaleValue { scaleValue = v; return }
            UserDefaults.standard.set(Double(v), forKey: Self.scaleKey)
            Self.scale = v
        }
    }

    private init() {
        let saved = UserDefaults.standard.object(forKey: Self.scaleKey) as? Double ?? 1
        let v = Self.clamp(CGFloat(saved))
        self.scaleValue = v
        Self.scale = v
    }

    var percentTitle: String { "\(Int((scaleValue * 100).rounded()))%" }
    var isDefault: Bool { abs(scaleValue - 1) < 0.001 }

    func reset() { scaleValue = 1 }

    /// − / + 按钮：按 5% 步进。
    func nudge(_ direction: Int) {
        guard direction != 0 else { return }
        adjust(by: direction > 0 ? Self.stepSize : -Self.stepSize)
    }

    func adjust(by delta: CGFloat) {
        scaleValue = Self.clamp(scaleValue + delta)
    }

    func reloadFromDefaults() {
        let saved = UserDefaults.standard.object(forKey: Self.scaleKey) as? Double ?? 1
        let v = Self.clamp(CGFloat(saved))
        if scaleValue != v { scaleValue = v }
        Self.scale = v
    }

    // MARK: 解析

    static func clamp(_ v: CGFloat) -> CGFloat {
        min(max(v, minScale), maxScale)
    }

    /// 字号缩放：主体倍率 × 角色覆盖，最小值兜到 8pt，避免脚注被压到读不清。
    static func scaled(_ size: CGFloat) -> CGFloat {
        max((size * scale).rounded(), 8)
    }

    /// 角色覆盖后的字号（role 为空则只吃全局倍率）。
    static func scaled(_ size: CGFloat, role: FontRole?) -> CGFloat {
        let local = role.flatMap { AppFontRoleStore.override(for: $0)?.scale }.map { CGFloat($0) } ?? scale
        return max((size * local).rounded(), 8)
    }

    /// 角色覆盖后的字重。
    static func weight(_ weight: Font.Weight, role: FontRole?) -> Font.Weight {
        guard let raw = role.flatMap({ AppFontRoleStore.override(for: $0)?.weight }) else { return weight }
        switch raw {
        case 300: return .light
        case 600: return .semibold
        case 800: return .heavy
        default: return .regular
        }
    }

    /// 角色覆盖后的字体族：nil = 跟随全局字体，"system" 视为系统字体（同样交出 nil）。
    static func family(role: FontRole?) -> String? {
        guard let role, let override = AppFontRoleStore.override(for: role),
              let family = override.family, family != "system" else { return nil }
        return family
    }
}

// MARK: - 局部（按角色）字体覆盖

/// 可以单独覆盖字体 / 字号 / 字重的界面角色。没设置的项一律「跟随全局」。
enum FontRole: String, CaseIterable, Identifiable, Codable {
    case nav
    case title
    case account
    case body
    case button
    case number
    case badge
    case sheet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nav: return "导航与底栏"
        case .title: return "页面标题"
        case .account: return "账号卡片"
        case .body: return "正文与列表"
        case .button: return "按钮"
        case .number: return "数字与日期"
        case .badge: return "徽章与角标"
        case .sheet: return "弹窗与面板"
        }
    }

    var detail: String {
        switch self {
        case .nav: return "顶部胶囊导航、底部标签栏、侧边栏"
        case .title: return "分区标题、页面大标题"
        case .account: return "我的页资料卡与平台账号"
        case .body: return "设置项、简介、说明文字"
        case .button: return "主按钮、胶囊按钮、菜单项"
        case .number: return "集数、热度、时间、统计数字"
        case .badge: return "新剧角标、排行数字、成就徽章"
        case .sheet: return "弹窗标题与面板内容"
        }
    }
}

/// 单个角色的覆盖值；全部为 nil 表示跟随全局。
struct FontRoleOverride: Codable, Equatable {
    var scale: Double? = nil
    var weight: Int? = nil
    /// nil = 跟随全局字体；"system" = 固定系统字体；其他 = 字体族名。
    var family: String? = nil

    var isInherited: Bool { scale == nil && weight == nil && family == nil }
}

final class AppFontRoleStore: ObservableObject {
    static let shared = AppFontRoleStore()
    static let key = "stv.text.roles"

    /// 供 `Font.stv` 同步读取。
    nonisolated(unsafe) static var snapshot: [String: FontRoleOverride] = [:]

    @Published private(set) var overrides: [String: FontRoleOverride]

    private init() {
        let loaded = Self.load()
        self.overrides = loaded
        Self.snapshot = loaded
    }

    static func override(for role: FontRole) -> FontRoleOverride? {
        snapshot[role.rawValue]
    }

    func override(for role: FontRole) -> FontRoleOverride? { overrides[role.rawValue] }

    func set(_ value: FontRoleOverride?, for role: FontRole) {
        if let value, !value.isInherited {
            overrides[role.rawValue] = value
        } else {
            overrides.removeValue(forKey: role.rawValue)
        }
        Self.persist(overrides)
    }

    func reset(_ role: FontRole) {
        overrides.removeValue(forKey: role.rawValue)
        Self.persist(overrides)
    }

    func resetAll() {
        overrides.removeAll()
        Self.persist(overrides)
    }

    func reloadFromDefaults() {
        let loaded = Self.load()
        if overrides != loaded { overrides = loaded }
        Self.snapshot = loaded
    }

    /// 已覆盖的角色数量，给入口行显示摘要。
    var customisedCount: Int { overrides.count }

    /// 导出成 JSON 字符串，供 `.idjbackup` 存放（不依赖内部类型版本）。
    func exportJSONString() -> String? {
        guard !overrides.isEmpty, let data = try? JSONEncoder().encode(overrides) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func load() -> [String: FontRoleOverride] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let map = try? JSONDecoder().decode([String: FontRoleOverride].self, from: data) else { return [:] }
        return map
    }

    private static func persist(_ map: [String: FontRoleOverride]) {
        snapshot = map
        guard let data = try? JSONEncoder().encode(map) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func persistFromBackup(_ map: [String: FontRoleOverride]) {
        snapshot = map
        shared.overrides = map
        guard let data = try? JSONEncoder().encode(map) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
