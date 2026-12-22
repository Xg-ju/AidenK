import SwiftUI
import UIKit

/// 「添加颜色」取色弹窗：色相 / 饱和度 / 亮度三条滑块 + Hex 输入 + 最近色板。
/// 这套自绘面板取代了原先 0.02 透明度藏起来的系统 ColorPicker：
/// 系统取色器的 Selection 绑定拿不到稳定回报（宽色域还会让 `UIColor(Color)` 取不到 RGB），
/// 才会出现「点了设置却没加进色板」。
struct AccentColorSheet: View {
    @ObservedObject var store: AppAccentStore = .shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var hue: Double = 0.2
    @State private var sat: Double = 0.86
    @State private var bri: Double = 0.96
    @State private var hexText: String = ""
    @State private var errorText: String?
    @FocusState private var hexFocused: Bool

    private var currentHex: String { Self.hex(hue: hue, sat: sat, bri: bri) }
    private var currentColor: Color { Color(uiColor: Self.uiColor(hex: currentHex) ?? .green) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    preview
                    hexRow
                    sliders
                    recents
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 8)
            }
            footer
        }
        .background(STVTheme.sheet)
        .onAppear(perform: loadInitial)
        .onChange(of: hue) { _ in syncHexFromSliders() }
        .onChange(of: sat) { _ in syncHexFromSliders() }
        .onChange(of: bri) { _ in syncHexFromSliders() }
    }

    // MARK: 头部

    private var header: some View {
        HStack {
            Button("取消") { dismiss() }
                .dsFont(15, .regular, role: .body)
                .foregroundStyle(STVTheme.secondary)
                .frame(minWidth: 44, minHeight: 44)
            Spacer(minLength: 0)
            Text("添加颜色")
                .dsFont(16, .semibold, role: .title)
                .foregroundStyle(STVTheme.text)
            Spacer(minLength: 0)
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(STVTheme.hairline).frame(height: 0.5) }
    }

    // MARK: 预览

    private var preview: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(currentColor)
                .frame(width: 64, height: 64)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(STVTheme.cardBorder, lineWidth: 0.8)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text("预览")
                    .dsFont(12, relativeTo: .caption, role: .body)
                    .foregroundStyle(STVTheme.tertiary)
                Text(currentHex)
                    .font(.stv(17, weight: .semibold, design: .monospaced, role: .number))
                    .foregroundStyle(STVTheme.text)
            }
            Spacer(minLength: 0)
        }
    }

    private var hexRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hex")
                .dsFont(12, relativeTo: .caption, role: .body)
                .foregroundStyle(STVTheme.tertiary)
            HStack(spacing: 8) {
                TextField("RRGGBB", text: $hexText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($hexFocused)
                    .font(.stv(15, weight: .medium, design: .monospaced, role: .number))
                    .foregroundStyle(STVTheme.text)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(errorText == nil ? STVTheme.glassBorder : Color.red.opacity(0.6), lineWidth: 0.9)
                    }
                    .onSubmit { applyHexText() }
            }
            if let errorText {
                Text(errorText)
                    .dsFont(12, relativeTo: .caption, role: .body)
                    .foregroundStyle(Color.red.opacity(0.85))
            }
        }
    }

    // MARK: 滑块

    private var sliders: some View {
        VStack(spacing: 14) {
            slider("色相", value: $hue, track: AnyView(hueTrack))
            slider("饱和度", value: $sat, track: AnyView(satTrack))
            slider("亮度", value: $bri, track: AnyView(briTrack))
        }
    }

    private func slider(_ title: String, value: Binding<Double>, track: AnyView) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .dsFont(12, relativeTo: .caption, role: .body)
                    .foregroundStyle(STVTheme.tertiary)
                Spacer(minLength: 0)
                Text("\(Int((value.wrappedValue * 100).rounded()))")
                    .font(.stv(12, weight: .medium, design: .monospaced, role: .number))
                    .foregroundStyle(STVTheme.secondary)
            }
            ZStack {
                track
                    .frame(height: 26)
                    .clipShape(Capsule())
                Slider(value: value, in: 0...1)
                    .tint(.clear)
                    .frame(height: 30)
            }
            .frame(height: 30)
        }
    }

    private var hueTrack: some View {
        LinearGradient(
            colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 0.9, brightness: 0.95) },
            startPoint: .leading, endPoint: .trailing
        )
    }
    private var satTrack: some View {
        LinearGradient(
            colors: [Color(hue: hue, saturation: 0, brightness: bri),
                     Color(hue: hue, saturation: 1, brightness: bri)],
            startPoint: .leading, endPoint: .trailing
        )
    }
    private var briTrack: some View {
        LinearGradient(
            colors: [.black, Color(hue: hue, saturation: sat, brightness: 1)],
            startPoint: .leading, endPoint: .trailing
        )
    }

    // MARK: 最近色

    private var recents: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最近使用")
                .dsFont(12, relativeTo: .caption, role: .body)
                .foregroundStyle(STVTheme.tertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(store.customColors, id: \.self) { hex in
                        Button {
                            hexFocused = false
                            if let c = Self.uiColor(hex: hex) {
                                var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                                c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
                                hue = Double(h); sat = Double(s); bri = Double(b)
                                hexText = Self.hex(hue: hue, sat: sat, bri: bri)
                                errorText = nil
                            }
                        } label: {
                            Circle()
                                .fill(AppAccentStore.fill(forHex: hex))
                                .frame(width: 32, height: 32)
                                .overlay { Circle().strokeBorder(STVTheme.cardBorder, lineWidth: 0.8) }
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("最近色 \(hex)")
                    }
                    if store.customColors.isEmpty {
                        Text("还没有自定义颜色")
                            .dsFont(12, relativeTo: .caption, role: .body)
                            .foregroundStyle(STVTheme.tertiary)
                            .frame(height: 44)
                    }
                }
            }
        }
    }

    // MARK: 底部

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(STVTheme.hairline).frame(height: 0.5)
            Button {
                hexFocused = false
                let target = hexText.trimmingCharacters(in: .whitespaces)
                let value = target.isEmpty ? currentHex : target
                if store.addHex(value) {
                    dismiss()
                } else {
                    errorText = "这个 Hex 无效，请填 6 位，例如 C8F542"
                }
            } label: {
                Text("完成")
                    .dsFont(16, .semibold, role: .body)
                    .foregroundStyle(STVTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(STVTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("accentSheet.confirm")
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    // MARK: 初始化与 Hex 联动

    private func loadInitial() {
        guard hexText.isEmpty else { return }
        let start = store.customHex ?? Self.hex(uiColor: UIColor(STVTheme.accent))
        guard let c = Self.uiColor(hex: start ?? "#C8F542") else { return }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue = Double(h); sat = Double(s); bri = Double(b)
        hexText = Self.hex(hue: hue, sat: sat, bri: bri)
    }

    private func syncHexFromSliders() {
        guard !hexFocused else { return }
        hexText = currentHex
        errorText = nil
    }

    private func applyHexText() {
        let raw = hexText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = Self.uiColor(hex: raw) else {
            errorText = "这个 Hex 无效，请填 6 位，例如 C8F542"
            return
        }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue = Double(h); sat = Double(s); bri = Double(b)
        hexText = Self.hex(hue: hue, sat: sat, bri: bri)
        errorText = nil
    }

    private static func hex(hue: Double, sat: Double, bri: Double) -> String {
        Self.hex(uiColor: UIColor(hue: CGFloat(hue), saturation: CGFloat(sat), brightness: CGFloat(bri), alpha: 1)) ?? "#C8F542"
    }

    private static func hex(uiColor: UIColor) -> String? {
        AppAccentStore.hex(uiColor)
    }

    private static func uiColor(hex: String) -> UIColor? {
        AppAccentStore.color(fromHex: hex)
    }
}
