import SwiftUI

/// 导航栏「发现」页：一个「切换平台」按钮 + 当前平台的内容。
/// 平台是一条数据（`DiscoverPlatform`），换平台只换 `current`，页面本身不跳转，
/// 所以从作品进详情再返回时，导航状态始终是干净的。
struct PlatformDiscoverView: View {
    @StateObject private var status = DiscoverStatusStore()
    @StateObject private var search = PlatformSearchModel()
    @State private var current: String = DiscoverPlatform.all.first?.id ?? "douyin"
    @State private var showLogin = false
    @State private var showPlatformPicker = false
    @State private var reloadToken = 0
    @Environment(\.layoutMetrics) private var layout

    private var platform: DiscoverPlatform {
        DiscoverPlatform.find(current) ?? DiscoverPlatform.all[0]
    }

    private var canLogin: Bool {
        platform.supportsCookieLogin && MyDouyinCoreBuiltin.isLinked
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            PlatformHomeView(platform: platform,
                             search: search,
                             showsOwnSearch: false,
                             reloadToken: reloadToken)
                .id(platform.id)
        }
        .background(STVTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            AchievementCenter.shared.noteTab(RootTabView.platformsTabId)
            AchievementCenter.shared.notePlatform(current)
            await status.refresh()
        }
        .sheet(isPresented: $showLogin) {
            CoreLoginSheet(platform: platform)
                .onDisappear {
                    reloadToken += 1
                    Task { await status.refresh() }
                }
        }
        .accessibilityIdentifier("screen.discover")
    }

    private var header: some View {
        HStack(spacing: 8) {
            switcher
            searchField
            if canLogin {
                Button {
                    DS.tick()
                    showLogin = true
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.stv(16, weight: .semibold))
                        .foregroundStyle(STVTheme.accent)
                        .frame(width: 40, height: 40)
                        .background(STVTheme.accentSoft, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("登录\(platform.name)")
            }
        }
        .padding(.horizontal, layout.useRail ? 28 : 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    /// 「切换平台」按钮：点开就是平台列表，选中即刻换成该平台的内容。
    /// 按钮上直接显示当前平台名，不用再猜现在在看哪个平台。
    /// 「切换平台」按钮：点开是我们自己画的浮层列表（不用系统 Menu），
    /// 这样列表里的名字也吃全局自定义字体。
    private var switcher: some View {
        Button {
            DS.tick()
            showPlatformPicker = true
        } label: {
            HStack(spacing: 6) {
                Text(platform.name)
                    .dsFont(15, .semibold, relativeTo: .subheadline)
                    .foregroundStyle(STVTheme.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(STVTheme.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(STVTheme.glass, in: Capsule())
            .overlay(Capsule().stroke(STVTheme.glassBorder, lineWidth: 0.8))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityIdentifier("discover.switchPlatform")
        .sheet(isPresented: $showPlatformPicker) {
            PlatformPickerSheet(current: current) { id in
                search.clear()
                current = id
                AchievementCenter.shared.notePlatform(id)
            }
        }
    }

    /// 搜索框挪到切换按钮右侧：图标 + 当前平台内的搜索。
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.stv(14, weight: .semibold))
                .foregroundStyle(STVTheme.tertiary)
            TextField("在\(platform.name)里搜", text: $search.keyword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.stv(15))
                .foregroundStyle(STVTheme.text)
                .submitLabel(.search)
                .onSubmit { search.submit() }
            if search.term != nil || !search.keyword.isEmpty {
                Button {
                    search.clear()
                    DS.tick()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(STVTheme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .background(STVTheme.glass, in: Capsule())
        .overlay(Capsule().stroke(STVTheme.glassBorder, lineWidth: 0.7))
        .accessibilityIdentifier("discover.search")
    }
}


/// 「切换平台」的自绘浮层：系统 `Menu` 的弹出层不跟自定义字体，这里换成自家列表。
struct PlatformPickerSheet: View {
    let current: String
    var onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(DiscoverPlatform.all) { item in
                        Button {
                            DS.tick()
                            onPick(item.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(item.id == current ? STVTheme.accentOnPrimary : STVTheme.accent)
                                    .frame(width: 34, height: 34)
                                    .background(item.id == current ? STVTheme.accent.opacity(0.9) : STVTheme.accentSoft,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .dsFont(15, .semibold, relativeTo: .subheadline)
                                        .foregroundStyle(STVTheme.text)
                                    if !item.detail.isEmpty {
                                        Text(item.detail)
                                            .dsFont(11, relativeTo: .caption)
                                            .foregroundStyle(STVTheme.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if item.id == current {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(STVTheme.accent)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 58)
                            .background(STVTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(STVTheme.bg.ignoresSafeArea())
            .navigationTitle("切换平台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
