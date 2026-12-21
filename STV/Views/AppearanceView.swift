import SwiftUI

/// 外观与主题（从「我的」进入）：主题、深浅、强调色、背景、文字（字体 / 字号 / 字重 / 文字颜色）。
/// 所有外观类设置都收在这一页；「我的」只留一个入口。导航位置项已移除。
struct AppearanceView: View {
    @ObservedObject private var theme = AppThemeStore.shared
    @ObservedObject private var accent = AppAccentStore.shared
    @ObservedObject private var text = AppTextStore.shared
    @ObservedObject private var fonts = AppFontStore.shared
    @ObservedObject private var background = AppBackgroundStore.shared

    @State private var showFontImport = false
    @State private var showBackground = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                themeSection
                modeSection
                accentSection
                textSection
                backgroundSection
                previewSection
                resetSection
            }
            .padding(.vertical, 16)
        }
        .background(STVTheme.bg.ignoresSafeArea())
        .navigationTitle("外观与主题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("外观与主题")
                .dsFont(20, .bold, relativeTo: .title3)
                .foregroundStyle(STVTheme.text)
            Text("\(theme.visualTheme.title) · \(theme.appearance.title) · \(accent.title) · \(text.summary)")
                .dsFont(12.5, relativeTo: .caption)
                .foregroundStyle(STVTheme.secondary)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .dsCard(20)
        .padding(.horizontal, 16)
    }

    // MARK: 主题

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("主题").dsFont(13, .semibold, relativeTo: .footnote)
                .foregroundStyle(STVTheme.secondary).padding(.horizontal, 20)
            HStack(spacing: 10) {
                ForEach(AppVisualTheme.allCases) { option in
                    themeTile(option)
                }
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private func themeTile(_ option: AppVisualTheme) -> some View {
        let on = theme.visualTheme == option
        let isGlass = option == .liquidGlass
        let previewAccent: Color = STVTheme.accent
        let previewBg: Color = scheme == .dark
            ? Color(red: 0.08, green: 0.08, blue: 0.095)
            : Color(red: 0.965, green: 0.955, blue: 0.925)

        return Button {
            guard !on else { return }
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { theme.visualTheme = option }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(previewBg)
                        .frame(height: 56)
                        .overlay(alignment: .topTrailing) {
                            Circle().fill(previewAccent.opacity(isGlass ? 0.30 : 0.20))
                                .frame(width: 34, height: 34).blur(radius: 8).offset(x: 6, y: -6)
                        }
                        .overlay {
                            if isGlass {
                                HStack(spacing: 6) {
                                    Capsule().fill(Color.white.opacity(0.34)).frame(width: 26, height: 8)
                                    Capsule().fill(Color.white.opacity(0.22)).frame(width: 16, height: 8)
                                }
                                .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            } else {
                                HStack(spacing: 4) {
                                    ForEach(0..<3, id: \.self) { _ in
                                        Capsule().fill(previewAccent.opacity(0.75)).frame(width: 14, height: 4)
                                    }
                                }
                                .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                    if on {
                        Image(systemName: "checkmark")
                            .font(.stv(11, weight: .bold))
                            .foregroundStyle(STVTheme.onAccent)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(STVTheme.accent))
                            .padding(6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).dsFont(14, .semibold).foregroundStyle(STVTheme.text).lineLimit(1)
                    Text(option.subtitle).dsFont(11, relativeTo: .caption2).foregroundStyle(STVTheme.tertiary).lineLimit(2)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(on ? STVTheme.accentSoft : Color.clear,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(on ? STVTheme.accentLine : Color.clear, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("appearance.theme.\(option.rawValue)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 深浅

    private var modeSection: some View {
        DSSection("外观", footer: "手机与平板共用同一档；跟随系统时随设备深浅色切换。") {
            HStack {
                SegmentedTabs(items: AppAppearanceMode.allCases,
                              selection: $theme.appearance,
                              label: \.title,
                              idPrefix: "appearance.mode")
            }
            .dsRow(vertical: 12)
        }
    }

    // MARK: 强调色

    private var accentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("强调色").dsFont(13, .semibold, relativeTo: .footnote)
                .foregroundStyle(STVTheme.secondary).padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 8), spacing: 12) {
                    ForEach(AppAccentStore.presets) { preset in
                        accentDot(preset)
                    }
                }
                Text("主按钮、进度条、角标、导航选中态一起换；「跟随主题」用主题自带配色。")
                    .dsFont(11.5, relativeTo: .caption2)
                    .foregroundStyle(STVTheme.tertiary)
                    .lineSpacing(2)
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private func accentDot(_ preset: AppAccentStore.Preset) -> some View {
        let on = accent.selectedID == preset.id
        let fill: Color = {
            guard let l = preset.light, let d = preset.dark else { return STVTheme.glass }
            return Color(UIColor { $0.userInterfaceStyle == .dark ? d : l })
        }()
        return Button {
            DS.tick()
            withAnimation(DS.select) { accent.select(preset.id) }
        } label: {
            ZStack {
                Circle().fill(fill)
                    .overlay { Circle().strokeBorder(STVTheme.glassBorder, lineWidth: preset.light == nil ? 0.9 : 0) }
                if on {
                    if preset.id == "auto" {
                        Image(systemName: "circle.dashed").font(.stv(12, weight: .bold)).foregroundStyle(STVTheme.text)
                    } else {
                        Image(systemName: "checkmark").font(.stv(11, weight: .heavy)).foregroundStyle(Color.white)
                    }
                }
            }
            .frame(width: 32, height: 32)
            .overlay { if on { Circle().strokeBorder(STVTheme.text, lineWidth: 1.6) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.title)
        .accessibilityIdentifier("appearance.accent.\(preset.id)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 背景

    private var backgroundSection: some View {
        DSSection("自定义背景（图片）",
                  footer: "图片存在本机，随 .idjbackup 一起备份；压暗建议 0.3 以上，保证文字对比度。") {
            DSRow(title: "启用背景图", icon: "photo.on.rectangle.angled", value: background.enabled ? "已开启" : "未开启") {
                DSSwitchControl(isOn: $background.enabled, label: "启用背景图")
            }
            DSRow(background.lightImage == nil && background.darkImage == nil ? "选择背景图片" : "更换背景图片",
                  icon: "square.and.arrow.down", chevron: true,
                  action: { DS.tick(); showBackground = true })
                .sheet(isPresented: $showBackground) {
                    NavigationStack {
                        ScrollView { AppBackgroundSettingsView().padding(16) }
                            .background(STVTheme.bg.ignoresSafeArea())
                            .navigationTitle("自定义背景")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .navigationBarTrailing) {
                                    Button("完成") { showBackground = false }
                                }
                            }
                    }
                    .presentationDetents([.large])
                }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("模糊").dsFont(15, .medium).foregroundStyle(STVTheme.text)
                    Spacer(minLength: 0)
                    Text("\(Int(background.blur.rounded()))").dsFont(13, relativeTo: .subheadline).foregroundStyle(STVTheme.tertiary)
                }
                DSSlider(value: $background.blur, range: 0...30, step: 1)
            }
            .dsRow(vertical: 10)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("压暗").dsFont(15, .medium).foregroundStyle(STVTheme.text)
                    Spacer(minLength: 0)
                    Text(String(format: "%.2f", background.dim)).dsFont(13, relativeTo: .subheadline).foregroundStyle(STVTheme.tertiary)
                }
                DSSlider(value: $background.dim, range: 0...0.8, step: 0.02)
            }
            .dsRow(vertical: 10)
        }
    }

    // MARK: 文字

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            fontCard
            sizeCard
            weightCard
            tintCard
        }
    }

    private var fontCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("字体").dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                Spacer(minLength: 0)
                Text(fonts.selectedID ?? text.fontTitle).dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.tertiary).lineLimit(1)
            }
            .padding(.horizontal, 20)

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(AppTextStore.fontPresets) { preset in
                        fontChip(preset)
                    }
                }
                .padding(14)
                Hairline().padding(.leading, 14)
                DSRow("导入字体文件", icon: "textformat",
                      subtitle: "支持 .ttf / .otf / .ttc，确认后全局生效",
                      value: fonts.selectedID == nil ? "未导入" : "已用", chevron: true,
                      action: { DS.tick(); showFontImport = true })
                    .sheet(isPresented: $showFontImport) {
                        NavigationStack {
                            ScrollView { AppFontSettingsView() }
                                .background(STVTheme.bg.ignoresSafeArea())
                                .navigationTitle("自定义字体")
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .navigationBarTrailing) {
                                        Button("完成") {
                                            text.syncImportedFamily(fonts.selectedID)
                                            showFontImport = false
                                        }
                                    }
                                }
                        }
                        .presentationDetents([.large])
                    }
            }
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private func fontChip(_ preset: AppTextStore.FontPreset) -> some View {
        let on = fonts.selectedID == nil && text.selectedPresetID == preset.id
        return Button {
            DS.tick()
            fonts.select(nil)
            withAnimation(DS.select) { text.selectFont(preset.id, importedFamily: nil) }
        } label: {
            VStack(spacing: 3) {
                Text("Aa 敢").font(.custom(preset.family ?? "PingFang SC", size: 15).weight(.semibold))
                    .foregroundStyle(STVTheme.text)
                Text(preset.title).dsFont(10.5, relativeTo: .caption2).foregroundStyle(STVTheme.tertiary)
            }
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(on ? STVTheme.accentSoft : STVTheme.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(on ? STVTheme.accentLine : Color.clear, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("appearance.font.\(preset.id)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var sizeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("字号").dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                Spacer(minLength: 0)
                Text("当前 \(text.scaleTitle)").dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.tertiary)
            }
            .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(Array(AppTextStore.scaleSteps.enumerated()), id: \.offset) { i, step in
                        let on = abs(step - text.scaleValue) < 0.001
                        Button {
                            DS.tick()
                            withAnimation(DS.select) { text.scaleValue = step }
                        } label: {
                            Text(AppTextStore.scaleStepTitles[i])
                                .dsFont(12, on ? .semibold : .regular, relativeTo: .caption)
                                .foregroundStyle(on ? STVTheme.onAccent : STVTheme.secondary)
                                .frame(maxWidth: .infinity).frame(height: 30)
                                .background(on ? STVTheme.accent : STVTheme.glass, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 10) {
                    Text("A").dsFont(11, .semibold).foregroundStyle(STVTheme.tertiary)
                    DSSlider(value: Binding(get: { Double(text.scaleValue) },
                                            set: { text.scaleValue = CGFloat($0) }),
                             range: Double(AppTextStore.minScale)...Double(AppTextStore.maxScale),
                             step: 0.01)
                    Text("A").dsFont(17, .semibold).foregroundStyle(STVTheme.tertiary)
                }
                HStack {
                    Text("85% ～ 130%，全局即时生效").dsFont(11, relativeTo: .caption2).foregroundStyle(STVTheme.tertiary)
                    Spacer(minLength: 0)
                    Button {
                        DS.tick()
                        withAnimation(DS.select) { text.scaleValue = 1.0 }
                    } label: {
                        Text("恢复标准").dsFont(12, .semibold, relativeTo: .caption).foregroundStyle(STVTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private var weightCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("字重").dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                Spacer(minLength: 0)
                Text(text.weightTitle).dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.tertiary)
            }
            .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(AppTextStore.WeightStep.allCases) { step in
                        let on = text.weight == step
                        Button {
                            DS.tick()
                            withAnimation(DS.select) { text.weight = step }
                        } label: {
                            Text(step.title)
                                .dsFont(12, on ? .semibold : .regular, relativeTo: .caption)
                                .foregroundStyle(on ? STVTheme.onAccent : STVTheme.secondary)
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(on ? STVTheme.accent : STVTheme.glass, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("appearance.weight.\(step.rawValue)")
                    }
                }
                Text("在原有字重基础上整体加粗 / 减细一档：标题仍比正文重，只是整页更硬或更轻。")
                    .dsFont(11.5, relativeTo: .caption2).foregroundStyle(STVTheme.tertiary).lineSpacing(2)
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private var tintCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("文字颜色").dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                Spacer(minLength: 0)
                Text(text.tintTitle).dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.tertiary)
            }
            .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 12) {
                    ForEach(AppTextStore.tints) { tint in
                        tintDot(tint)
                    }
                }
                Text("统一替换标题 / 正文 / 次要文字三级的色相，层级靠透明度区分。")
                    .dsFont(11.5, relativeTo: .caption2).foregroundStyle(STVTheme.tertiary).lineSpacing(2)
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    private func tintDot(_ tint: AppTextStore.Tint) -> some View {
        let on = text.tintID == tint.id
        return Button {
            DS.tick()
            withAnimation(DS.select) { text.selectTint(tint.id) }
        } label: {
            ZStack {
                Circle()
                    .fill(tint.color.map { Color($0) } ?? STVTheme.glass)
                    .overlay { Circle().strokeBorder(STVTheme.glassBorder, lineWidth: tint.color == nil ? 0.9 : 0) }
                if on {
                    if tint.color == nil {
                        Image(systemName: "circle.dashed").font(.stv(12, weight: .bold)).foregroundStyle(STVTheme.text)
                    } else {
                        Image(systemName: "checkmark").font(.stv(11, weight: .heavy)).foregroundStyle(Color.black.opacity(0.72))
                    }
                }
            }
            .frame(width: 32, height: 32)
            .overlay { if on { Circle().strokeBorder(STVTheme.text, lineWidth: 1.6) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tint.title)
        .accessibilityIdentifier("appearance.tint.\(tint.id)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 预览

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("文字预览").dsFont(13, .semibold, relativeTo: .footnote)
                .foregroundStyle(STVTheme.secondary).padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 7) {
                Text("夜行列车 · 第 8 话")
                    .font(.stv(16, weight: .bold)).foregroundStyle(STVTheme.text)
                Text("深夜末班车驶进不存在的站台，每节车厢都载着一段被抹掉的记忆。")
                    .font(.stv(12.5)).foregroundStyle(STVTheme.secondary).lineSpacing(4)
                Text("次要文字 · 第 8 话 / 共 24 话 · 32P")
                    .font(.stv(11)).foregroundStyle(STVTheme.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .dsCard(20)
            .padding(.horizontal, 16)
        }
    }

    // MARK: 重置

    private var resetSection: some View {
        DSSection("其他", footer: "只重置外观与文字，不动账号、收藏、观看历史与插件。") {
            DSRow("恢复默认外观", icon: "arrow.counterclockwise", role: .destructive, action: {
                DS.tick()
                withAnimation(DS.select) {
                    text.reset()
                    accent.reset()
                    theme.appearance = .system
                }
            })
        }
    }
}
