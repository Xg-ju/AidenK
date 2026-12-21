import SwiftUI
import UIKit

// MARK: - 强调色

/// 强调色：跟随主题 + 7 个预设。选色后主按钮、进度条、角标、导航选中态一起换。
/// `STVTheme.accent` 直接读这里的 `activePair`，所以切换后无需重启、无需重新构建视图树。
final class AppAccentStore: ObservableObject {
    static let shared = AppAccentStore()

    struct Preset: Identifiable, Hashable {
        let id: String
        let title: String
        let light: UIColor?
        let dark: UIColor?
    }

    static let presets: [Preset] = [
        Preset(id: "auto", title: "跟随主题", light: nil, dark: nil),
        Preset(id: "red", title: "赤红",
               light: UIColor(red: 0.898, green: 0.035, blue: 0.078, alpha: 1),
               dark: UIColor(red: 0.937, green: 0.106, blue: 0.145, alpha: 1)),
        Preset(id: "lime", title: "青柠",
               light: UIColor(red: 0.310, green: 0.420, blue: 0.000, alpha: 1),
               dark: UIColor(red: 0.784, green: 0.961, blue: 0.259, alpha: 1)),
        Preset(id: "blue", title: "海蓝",
               light: UIColor(red: 0.149, green: 0.400, blue: 0.902, alpha: 1),
               dark: UIColor(red: 0.298, green: 0.553, blue: 1.000, alpha: 1)),
        Preset(id: "purple", title: "鸢尾",
               light: UIColor(red: 0.478, green: 0.318, blue: 0.769, alpha: 1),
               dark: UIColor(red: 0.647, green: 0.498, blue: 0.878, alpha: 1)),
        Preset(id: "pink", title: "绯樱",
               light: UIColor(red: 0.839, green: 0.208, blue: 0.475, alpha: 1),
               dark: UIColor(red: 1.000, green: 0.494, blue: 0.702, alpha: 1)),
        Preset(id: "orange", title: "落日",
               light: UIColor(red: 0.835, green: 0.459, blue: 0.078, alpha: 1),
               dark: UIColor(red: 1.000, green: 0.635, blue: 0.290, alpha: 1)),
        Preset(id: "cyan", title: "冷青",
               light: UIColor(red: 0.106, green: 0.541, blue: 0.569, alpha: 1),
               dark: UIColor(red: 0.353, green: 0.831, blue: 0.851, alpha: 1)),
    ]

    static let selectedKey = "stv.accent.selected"

    /// 给 `STVTheme.accent` 这类非隔离上下文同步读取。
    nonisolated(unsafe) static var activePair: (light: UIColor, dark: UIColor)?

    @Published private(set) var selectedID: String

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.selectedKey) ?? "auto"
        let id = Self.presets.contains(where: { $0.id == saved }) ? saved : "auto"
        selectedID = id
        Self.activePair = Self.pair(for: id)
    }

    var current: Preset { Self.presets.first { $0.id == selectedID } ?? Self.presets[0] }
    var title: String { current.title }
    var isCustom: Bool { Self.activePair != nil }

    func select(_ id: String) {
        guard selectedID != id, Self.presets.contains(where: { $0.id == id }) else { return }
        selectedID = id
        UserDefaults.standard.set(id, forKey: Self.selectedKey)
        Self.activePair = Self.pair(for: id)
        // 状态栏在外观变化后要重刷；Refresh 走主线程，避免从非隔离上下文直接调 MainActor 方法。
        DispatchQueue.main.async {
            StatusBarGate.shared.refreshAppearance(animated: false, reason: "accentChanged")
        }
    }

    func reset() { select("auto") }

    /// 备份恢复后用：重新读 UserDefaults 并同步生效状态。
    func reloadFromDefaults() {
        let saved = UserDefaults.standard.string(forKey: Self.selectedKey) ?? "auto"
        let id = Self.presets.contains(where: { $0.id == saved }) ? saved : "auto"
        if selectedID != id { selectedID = id }
        Self.activePair = Self.pair(for: id)
    }

    private static func pair(for id: String) -> (light: UIColor, dark: UIColor)? {
        guard let p = presets.first(where: { $0.id == id }), let l = p.light, let d = p.dark else { return nil }
        return (l, d)
    }
}

// MARK: - 文字

/// 全局文字设置：字号倍率、字重、文字颜色（三级共用一套色相）+ 内置字体预设。
/// 这些值要能从 `Font.stv(...)` / `dsFont(...)` 这种非隔离上下文同步取用，所以真正生效的状态放在 `nonisolated(unsafe) static`。
final class AppTextStore: ObservableObject {
    static let shared = AppTextStore()

    // MARK: 字重

    enum WeightStep: Int, CaseIterable, Identifiable {
        case light = 300, regular = 400, medium = 600, bold = 800

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .light: return "细 300"
            case .regular: return "常规 400"
            case .medium: return "中 600"
            case .bold: return "粗 800"
            }
        }
        var offset: Int {
            switch self {
            case .light: return -1
            case .regular: return 0
            case .medium: return 1
            case .bold: return 2
            }
        }
    }

    // MARK: 字体

    struct FontPreset: Identifiable, Hashable {
        let id: String
        let title: String
        /// nil 表示系统字体（SF / 苹方）。
        let family: String?
    }

    /// 只用系统自带、确认存在的族名；导入的 .ttf / .otf 走 AppFontStore，单列一行。
    static let fontPresets: [FontPreset] = [
        FontPreset(id: "system", title: "系统", family: nil),
        FontPreset(id: "heiti", title: "黑体", family: "Heiti SC"),
        FontPreset(id: "yuanti", title: "圆体", family: "Yuanti SC"),
        FontPreset(id: "hand", title: "手写", family: "Hannotate SC"),
    ]

    // MARK: 文字颜色

    struct Tint: Identifiable, Hashable {
        let id: String
        let title: String
        let color: UIColor?
    }

    static let tints: [Tint] = [
        Tint(id: "auto", title: "主题默认", color: nil),
        Tint(id: "white", title: "纯白", color: UIColor(white: 1, alpha: 1)),
        Tint(id: "gray", title: "雾灰", color: UIColor(red: 0.851, green: 0.851, blue: 0.851, alpha: 1)),
        Tint(id: "cream", title: "暖米", color: UIColor(red: 0.961, green: 0.914, blue: 0.835, alpha: 1)),
        Tint(id: "blue", title: "浅蓝", color: UIColor(red: 0.812, green: 0.890, blue: 1.000, alpha: 1)),
        Tint(id: "pink", title: "浅粉", color: UIColor(red: 1.000, green: 0.851, blue: 0.894, alpha: 1)),
        Tint(id: "green", title: "薄荷", color: UIColor(red: 0.788, green: 0.961, blue: 0.851, alpha: 1)),
    ]

    // MARK: 生效状态（非隔离，供字体解析同步读取）

    nonisolated(unsafe) static var scale: CGFloat = 1
    nonisolated(unsafe) static var weightOffset: Int = 0
    nonisolated(unsafe) static var tint: UIColor?
    /// 实际族名：内置预设族名，或 AppFontStore 里导入的族名。
    nonisolated(unsafe) static var familyName: String?
    nonisolated(unsafe) static var presetID: String = "system"

    static let scaleKey = "stv.text.scale"
    static let weightKey = "stv.text.weight"
    static let tintKey = "stv.text.tint"
    static let presetKey = "stv.text.preset"

    static let minScale: CGFloat = 0.85
    static let maxScale: CGFloat = 1.30
    static let scaleSteps: [CGFloat] = [0.85, 1.0, 1.12, 1.22, 1.30]
    static let scaleStepTitles = ["小", "标准", "大", "超大", "特大"]

    @Published var scaleValue: CGFloat {
        didSet {
            let v = Self.clampScale(scaleValue)
            if v != scaleValue { scaleValue = v; return }
            UserDefaults.standard.set(Double(v), forKey: Self.scaleKey)
            Self.scale = v
        }
    }

    @Published var weight: WeightStep {
        didSet {
            UserDefaults.standard.set(weight.rawValue, forKey: Self.weightKey)
            Self.weightOffset = weight.offset
        }
    }

    @Published private(set) var tintID: String
    @Published private(set) var preset: String

    private init() {
        let d = UserDefaults.standard
        let savedScale = d.object(forKey: Self.scaleKey) as? Double ?? 1.12
        let s = Self.clampScale(CGFloat(savedScale))
        scaleValue = s
        let savedWeight = d.object(forKey: Self.weightKey) as? Int ?? WeightStep.regular.rawValue
        weight = WeightStep(rawValue: savedWeight) ?? .regular
        let savedTint = d.string(forKey: Self.tintKey) ?? "auto"
        tintID = Self.tints.contains { $0.id == savedTint } ? savedTint : "auto"
        let savedPreset = d.string(forKey: Self.presetKey) ?? "system"
        preset = Self.fontPresets.contains { $0.id == savedPreset } ? savedPreset : "system"

        Self.scale = s
        Self.weightOffset = weight.offset
        Self.tint = Self.tints.first { $0.id == tintID }?.color
        Self.applyFont(importedFamily: AppFontStore.shared.selectedID)
    }

    // MARK: 变更

    func selectTint(_ id: String) {
        guard tintID != id, let t = Self.tints.first(where: { $0.id == id }) else { return }
        tintID = id
        UserDefaults.standard.set(id, forKey: Self.tintKey)
        Self.tint = t.color
    }

    func selectFont(_ id: String, importedFamily: String?) {
        guard Self.fontPresets.contains(where: { $0.id == id }) else { return }
        preset = id
        UserDefaults.standard.set(id, forKey: Self.presetKey)
        Self.applyFont(importedFamily: importedFamily)
    }

    /// 导入字体被选中 / 取消时同步生效族名（导入字体优先于内置预设）。
    func syncImportedFamily(_ family: String?) {
        Self.applyFont(importedFamily: family)
    }

    func reset() {
        scaleValue = 1.0
        weight = .regular
        selectTint("auto")
        selectFont("system", importedFamily: AppFontStore.shared.selectedID)
        UserDefaults.standard.set(1.0, forKey: Self.scaleKey)
    }

    var selectedPresetID: String { preset }

    /// 备份恢复后用：重新读 UserDefaults 并同步生效状态。
    func reloadFromDefaults() {
        let d = UserDefaults.standard
        let s = Self.clampScale(CGFloat(d.object(forKey: Self.scaleKey) as? Double ?? 1.12))
        if scaleValue != s { scaleValue = s }
        let w = WeightStep(rawValue: d.object(forKey: Self.weightKey) as? Int ?? WeightStep.regular.rawValue) ?? .regular
        if weight != w { weight = w }
        let savedTint = d.string(forKey: Self.tintKey) ?? "auto"
        let tid = Self.tints.contains { $0.id == savedTint } ? savedTint : "auto"
        if tintID != tid {
            tintID = tid
            Self.tint = Self.tints.first { $0.id == tid }?.color
        }
        let savedPreset = d.string(forKey: Self.presetKey) ?? "system"
        let pid = Self.fontPresets.contains { $0.id == savedPreset } ? savedPreset : "system"
        if preset != pid { preset = pid }
        Self.applyFont(importedFamily: AppFontStore.shared.selectedID)
    }

    var scaleTitle: String { "\(Int((scaleValue * 100).rounded()))%" }
    var weightTitle: String { weight.title }
    var tintTitle: String { Self.tints.first { $0.id == tintID }?.title ?? "主题默认" }
    var fontTitle: String {
        if let imported = AppFontStore.shared.selectedID { return imported }
        return Self.fontPresets.first { $0.id == preset }?.title ?? "系统"
    }
    var summary: String { "\(fontTitle) · \(scaleTitle) · \(weightTitle) · \(tintTitle)" }

    // MARK: 解析

    static func clampScale(_ v: CGFloat) -> CGFloat {
        min(max(v, minScale), maxScale)
    }

    static func scaled(_ size: CGFloat) -> CGFloat {
        let v = size * scale
        // 小字号至少别被缩到 8pt 以下，否则脚注读不清。
        return max(v, 8).rounded()
    }

    static func adjusted(_ weight: Font.Weight) -> Font.Weight {
        guard weightOffset != 0 else { return weight }
        let ladder: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let idx = ladder.firstIndex(of: weight) ?? 3
        let moved = min(max(idx + weightOffset, 0), ladder.count - 1)
        return ladder[moved]
    }

    /// 三级文字的颜色覆盖；`alpha` 是相对主色的透明度（正文 1、次要 0.72、三级 0.55）。
    static func tinted(_ alpha: CGFloat) -> Color? {
        guard let tint else { return nil }
        return Color(tint.withAlphaComponent(alpha))
    }

    private static func applyFont(importedFamily: String?) {
        if let importedFamily {
            familyName = importedFamily
            return
        }
        let id = UserDefaults.standard.string(forKey: presetKey) ?? "system"
        presetID = id
        familyName = fontPresets.first { $0.id == id }?.family
    }
}
