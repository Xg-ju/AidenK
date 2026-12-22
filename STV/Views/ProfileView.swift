import SwiftUI

struct ProfileView: View {
    @State private var message: String?
    @State private var loginPluginID: String?
    @State private var backupBusy: String?
    @State private var refreshTick = 0
    @State private var showUpdateMirror = false
    @State private var showReleaseList = false

    @ObservedObject private var webdav = WebDAVSync.shared
    @ObservedObject private var theme = AppThemeStore.shared
    @ObservedObject private var updater = AppUpdater.shared
    @Environment(\.layoutMetrics) private var layout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("我的").dsFont(32, .heavy, relativeTo: .largeTitle).foregroundStyle(STVTheme.text)
                            .accessibilityAddTraits(.isHeader)
                        YMDoodleSparkle()
                            .fill(STVTheme.accent)
                            .frame(width: 15, height: 15)
                            .rotationEffect(.degrees(12))
                    }
                    YMAnimatedWave(waves: 3, color: STVTheme.accent.opacity(0.75), lineWidth: 2.2, speed: 1.8, active: false)
                        .frame(width: 62, height: 8)
                }
                // 标题和卡片用同一套水平边距：卡片左缘正好贴住「我的」标题左缘。
                .padding(.horizontal, layout.pagePadding)

                if layout.tier == .expanded {
                    // 两栏严格等宽：宽度由布局给，不由内容 ideal 宽决定（右栏内容不再挤窄左栏）。
                    EqualHSplit(spacing: 20) {
                        VStack(alignment: .leading, spacing: 18) {
                            ProfileAccountSection()
                            ProfileLibrary(compactGrid: true)
                            // 账号管理：平台账号 + 片源插件账号合成一张卡，放在「我的收藏」下方、「外观与主题」上方。
                            AccountManagementCard(message: $message, loginPluginID: $loginPluginID)
                            ProfileLinks(refreshTick: refreshTick)
                            versionFooter
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 18) {
                            ProfileAppearanceSection()
                            updateSection
                            backupAndMaintenance
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // 卡片自带 16pt 内边距，这里补到 pagePadding，让左缘与标题对齐。
                    .padding(.horizontal, layout.pagePadding - 16)
                    .frame(maxWidth: 1240)
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        ProfileAccountSection()
                        ProfileLibrary()
                        AccountManagementCard(message: $message, loginPluginID: $loginPluginID)
                        ProfileAppearanceSection()
                        ProfileLinks(refreshTick: refreshTick)
                        updateSection
                        backupAndMaintenance
                        versionFooter
                    }
                    .padding(.horizontal, layout.pagePadding - 16)
                    .frame(maxWidth: layout.tier == .medium ? 740 : .infinity)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8).padding(.bottom, 24)
            // 切高亮色 / 换字体这类整树重建后，滚回原来的位置而不是弹回顶部。
            .background(ScrollOffsetKeeper(key: "profile"))
            .compatScrollContent()
        }
        .scrollIndicators(.hidden)
        .dsStatusFade()
        .dsAmbient(cool: true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: Binding(get: { loginPluginID.map(LoginTarget.init) }, set: { loginPluginID = $0?.id })) { t in
            PluginLoginSheet(pluginID: t.id) {
                if let p = PluginAccountManager.shared.profile(for: t.id) {
                    message = "已登录：\(p.nickname)"
                }
                if PluginStore.snapshot(t.id)?.manifest.type == .music {
                    Task { _ = await MusicStore.shared.syncCloudPlaylists() }
                }
            }
        }
        .sheet(isPresented: $showUpdateMirror) {
            AppUpdateMirrorSheet(updater: updater) { toast in
                message = toast
            }
        }
        .sheet(isPresented: $showReleaseList) {
            AppReleaseListSheet(updater: updater)
        }
        .dsToast($message, icon: "checkmark.circle.fill", bottom: 16)
    }

    private struct LoginTarget: Identifiable { let id: String }

    @ViewBuilder private var updateSection: some View {
        DSSection("版本列表", separatorInset: 58) {
            DSRow(
                "iOS 版本列表",
                icon: "clock.arrow.circlepath",
                subtitle: "查看全部 iOS 历史版本，可按需手动下载 IPA 升级或回退",
                value: updater.currentVersionString,
                chevron: true
            ) {
                showReleaseList = true
            }
            DSRow(
                "下载加速镜像",
                icon: "network",
                subtitle: "国内网络可配置 GitHub 加速前缀",
                value: updater.mirrorLabel,
                chevron: true
            ) {
                showUpdateMirror = true
            }
        }
    }

    @ViewBuilder private var backupAndMaintenance: some View {
        DSSection(
            "数据备份与迁移",
            footer: "支持 WebDAV 多端同步进度与插件；换证书自签或换机前也可导出本地备份，退到后台会自动写入系统「文件 → 我的 iPhone → i短剧 → AutoBackup」防掉签。",
            separatorInset: 58
        ) {
            DSLinkRow("WebDAV 多端同步", route: Route.webdav, icon: "icloud.and.arrow.up", value: webdav.statusBadge)
            DSRow(
                backupBusy == "export" ? "正在打包备份…" : "导出全量备份",
                icon: "square.and.arrow.up",
                subtitle: "插件、片源、观看历史、收藏、书源与小说"
            ) { Task { await exportBackup() } }
            DSRow(
                backupBusy == "import" ? "正在恢复备份…" : "从备份文件恢复",
                icon: "arrow.down.doc",
                subtitle: "导入 .idjbackup 无损合并恢复"
            ) { Task { await importBackup() } }
        }
        DSSection("维护", separatorInset: 58) {
            maintenance("重启插件运行时", "arrow.counterclockwise") {
                PluginRuntime.unloadAll()
                message = "已重载所有插件运行时"
            }
            maintenance("清空封面缓存", "photo.stack") { await CoverStore.shared.clear(); message = "封面缓存已清空" }
            maintenance("清空播放缓存", "trash") {
                await Task.detached { try? FileManager.default.removeItem(at: EpisodePlaybackLoader.cacheDir) }.value
                message = "播放缓存已清空"
            }
        }
    }

    private var versionFooter: some View {
        Text("所有数据由本机直连上游，观看记录和收藏只保存在本机。\n\(Self.versionText)")
            .dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.tertiary).lineSpacing(3).padding(.horizontal, 20)
            .contentShape(Rectangle())
            .onTapGesture { AchievementCenter.shared.bump("version.tap", threshold: 7) }
    }

    static var versionText: String {
        let i = Bundle.main.infoDictionary
        return "i短剧 \(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }

    private func maintenance(_ t: String, _ icon: String, _ action: @escaping () async -> Void) -> some View {
        DSRow(t, icon: icon) { Task { await action() } }
    }

    private func exportBackup() async {
        guard backupBusy == nil else { return }
        backupBusy = "export"
        defer { backupBusy = nil }
        do {
            let url = try await AppBackup.exportTemporaryFile()
            AchievementCenter.shared.note("backup.used")
            await SystemFilePicker.shareFile(url)
        } catch {
            message = "备份失败：\(error.localizedDescription)"
        }
    }

    private func importBackup() async {
        guard backupBusy == nil else { return }
        let urls = await SystemFilePicker.pick(types: [.data, .json, .item])
        guard let url = urls.first else { return }
        backupBusy = "import"
        defer { backupBusy = nil }
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try SystemFilePicker.readAndClean(url, maxBytes: 128 << 20)
            }.value
            let summary = try await AppBackup.restore(from: loaded.data)
            AchievementCenter.shared.note("backup.used")
            refreshTick += 1
            message = summary.toastText
        } catch CocoaError.fileReadTooLarge {
            message = "备份文件过大（超过 128 MB）"
        } catch {
            message = error.localizedDescription
        }
    }
}

// Every block observes only what it shows: playback progress, plugin installs or a profile refresh re-render one block.

/// 「账号管理」：平台账号 + 片源插件账号合成一张卡，放在「我的收藏」下面、「外观与主题」上面。
private struct AccountManagementCard: View {
    @Binding var message: String?
    @Binding var loginPluginID: String?

    var body: some View {
        DSSection("账号管理", separatorInset: 58) {
            PlatformAccountsCard(rowStyle: true)
            PluginAccountsSection(message: $message, loginPluginID: $loginPluginID, rowStyle: true)
        }
    }
}

private struct PluginAccountsSection: View {
    @Binding var message: String?
    @Binding var loginPluginID: String?
    /// true = 只画「账号管理」卡里的一行（自带弹窗），不单独占一张卡。
    var rowStyle = false
    @State private var showAllSheet = false
    @ObservedObject private var store = PluginStore.shared
    @ObservedObject private var accounts = PluginAccountManager.shared

    /// Music plugin logins belong in the Music module's own account settings, not on the main Profile header.
    private var loginPlugins: [InstalledPlugin] {
        store.visiblePlugins.filter { $0.enabled && $0.manifest.allowsLogin && $0.manifest.type != .music }
    }

    private var pluginSubtitle: String {
        guard !loginPlugins.isEmpty else { return "暂无可登录的片源插件" }
        let logged = loginPlugins.filter { accounts.profile(for: $0.id) != nil }.count
        return logged > 0
            ? "已登录 \(logged)/\(loginPlugins.count) 个，点此管理与同步"
            : "可登录 \(loginPlugins.count) 个片源插件账号，同步观看进度与收藏"
    }

    var body: some View {
        if rowStyle {
            Button { showAllSheet = true } label: {
                DSRowLabel(title: "片源插件账号", icon: "person.2.circle", subtitle: pluginSubtitle, chevron: true).dsRow()
            }
            .buttonStyle(DSRowPress())
            .sheet(isPresented: $showAllSheet) { pluginSheet }
            .accessibilityIdentifier("profile.pluginAccounts")
        } else if loginPlugins.count == 1, let plugin = loginPlugins.first {
            accountCard(plugin)
                .padding(.horizontal, 16)
        } else if loginPlugins.count > 1 {
            let loggedCount = loginPlugins.filter { accounts.profile(for: $0.id) != nil }.count
            Button { showAllSheet = true } label: {
                HStack(spacing: 12) {
                    IconWell(systemName: "person.2.circle", size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("片源插件账号").dsFont(16, .semibold, relativeTo: .headline).foregroundStyle(STVTheme.text)
                        Text(loggedCount > 0 ? "已登录 \(loggedCount)/\(loginPlugins.count) 个，点此管理与同步" : "可登录 \(loginPlugins.count) 个片源插件账号，同步观看进度与收藏")
                            .dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.stv(13, weight: .semibold)).foregroundStyle(STVTheme.tertiary)
                }
                .padding(14)
                .dsCard(20)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .sheet(isPresented: $showAllSheet) { pluginSheet }
        }
    }

    private var pluginSheet: some View {
        NavigationStack {
            ScrollView {
                if loginPlugins.isEmpty {
                    Text("装一个需要登录的片源插件后，这里可以管理它的账号。")
                        .dsFont(13, relativeTo: .footnote, role: .body)
                        .foregroundStyle(STVTheme.textTertiary)
                        .padding(.horizontal, 4)
                        .padding(.top, 8)
                } else {
                    VStack(spacing: 12) {
                        ForEach(loginPlugins) { plugin in
                            accountCard(plugin)
                        }
                    }
                }
            }
            .padding(16)
            .background(STVTheme.bg)
            .navigationTitle("片源插件账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showAllSheet = false } }
            }
        }
    }

    private func accountCard(_ plugin: InstalledPlugin) -> some View {
        let pid = plugin.id
        let prof = accounts.profile(for: pid)
        return HStack(spacing: 12) {
            if let prof {
                if !prof.avatarUrl.isEmpty {
                    CoverView(url: prof.avatarUrl, corner: 24, maxPixelSize: CoverPixels.thumb).frame(width: 48, height: 48)
                } else {
                    Circle().fill(STVTheme.accentSoft).frame(width: 48, height: 48)
                        .overlay(Text(String(prof.nickname.prefix(1))).font(.stv(17, weight: .semibold)).foregroundStyle(STVTheme.accent))
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(prof.nickname).dsFont(17, .semibold, relativeTo: .headline).foregroundStyle(STVTheme.text).lineLimit(1)
                        DSTag(text: plugin.manifest.name)
                    }
                    Text(accounts.lastSyncNote[pid] ?? (prof.subtitle.isEmpty ? "已连接，观看进度与收藏自动同步" : prof.subtitle))
                        .dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    Task {
                        await accounts.syncAccount(pid, force: true)
                        message = accounts.lastSyncNote[pid] ?? "同步完成"
                    }
                } label: {
                    MiniButtonLabel(title: accounts.syncing.contains(pid) ? "同步中" : "同步", tint: STVTheme.accent, ground: STVTheme.accentSoft)
                }
                .buttonStyle(PressScale())
                Button {
                    Task {
                        await accounts.logout(pid)
                        message = "已退出 \(plugin.manifest.name) 账号"
                    }
                } label: { MiniButtonLabel(title: "退出", tint: STVTheme.secondary, ground: STVTheme.glass) }
                .buttonStyle(PressScale())
            } else {
                IconWell(systemName: accounts.supportsQrLogin(pid) ? "qrcode.viewfinder" : "person.crop.circle", size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(plugin.manifest.name) 登录").dsFont(17, .semibold, relativeTo: .headline).foregroundStyle(STVTheme.text).lineLimit(1)
                    Text(accounts.supportsQrLogin(pid) ? "扫码连接账号，同步观看进度与收藏" : "登录插件账号，同步云端记录")
                        .dsFont(12, relativeTo: .caption).foregroundStyle(STVTheme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    showAllSheet = false
                    loginPluginID = pid
                } label: {
                    PillButtonLabel(title: accounts.supportsQrLogin(pid) ? "去扫码" : "去登录", small: true)
                }
                .buttonStyle(PressScale())
            }
        }
        .padding(14)
        .dsCard(20)
        .task(id: pid) {
            if accounts.isLoggedIn(pid) { _ = await accounts.refreshProfile(pid, pullAfter: false) }
        }
    }
}

private struct ProfileLibrary: View {
    var compactGrid = false
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var profile = LocalProfileStore.shared
    @Environment(\.layoutMetrics) private var layout
    var body: some View {
        let watching = Array(library.continueWatching.prefix(10)), favorites = library.favorites
        let preview = Array(favorites.prefix(6))
        let landscape = preview.first?.isLandscapeCover ?? false
        let cols: [GridItem] = compactGrid
            ? Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: landscape ? 2 : 3)
            : (landscape ? layout.wideGridItems(spacing: 10) : layout.posterGridItems(spacing: 10))
        if !watching.isEmpty { ContinueRow(items: watching) }
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "我的收藏") {
                NavigationLink(value: Route.favorites) { MoreLabel(title: favorites.isEmpty ? "管理" : "管理 · \(favorites.count)") }.buttonStyle(.plain)
            }
            if favorites.isEmpty {
                Text("在详情页或播放页点 ♥ 收藏").dsFont(14, relativeTo: .subheadline).foregroundStyle(STVTheme.secondary).padding(.horizontal, 16)
            } else {
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(preview) { s in
                        FavoriteManageCell(series: s, landscape: landscape) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(DS.select) { library.removeFavorite(s) }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        DSSection(separatorInset: 58) {
            if profile.showHistoryGroup {
                DSLinkRow("观看历史", route: Route.history, icon: "clock.arrow.circlepath", value: watching.isEmpty ? nil : "\(library.continueWatching.count)")
            }
            DSLinkRow("剧星榜", route: Route.actorRank, icon: "star.circle")
            DSLinkRow("我的收藏", route: Route.favorites, icon: "heart", value: "\(favorites.count)")
        }
    }
}

private struct ProfileAppearanceSection: View {
    @ObservedObject private var theme = AppThemeStore.shared
    @ObservedObject private var fonts = AppFontStore.shared
    @ObservedObject private var accent = AppAccentStore.shared
    @ObservedObject private var background = AppBackgroundStore.shared
    @ObservedObject private var profile = LocalProfileStore.shared
    @State private var showBackground = false
    @State private var showFonts = false
    @State private var showShowcase = false
    @State private var showPicker = false
    @State private var editingHex: String?
    @State private var toast: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外观与主题")
                .dsFont(13, .semibold, relativeTo: .footnote)
                .foregroundStyle(STVTheme.secondary)
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(AppVisualTheme.allCases) { option in
                        themeTile(option)
                    }
                }

                SegmentedTabs(
                    items: AppAppearanceMode.allCases,
                    selection: $theme.appearance,
                    label: \.title,
                    idPrefix: "profile.appearance"
                )
            }
            .padding(14)
            .dsCard(20)
            .padding(.horizontal, 16)

            // 一张卡里按行排：自定义高亮 → 自定义背景 → 自定义字体 → 显示设置。
            DSSection(separatorInset: 58) {
                accentRow

                DSRow("自定义背景", icon: "photo.on.rectangle.angled",
                      value: background.enabled && background.hasImage ? "已开启" : "未开启", chevron: true,
                      action: {
                    DS.tick()
                    showBackground = true
                })
                .accessibilityIdentifier("profile.background")
                .sheet(isPresented: $showBackground) {
                    NavigationStack {
                        ScrollView { AppBackgroundSettingsView().padding(16) }
                            .background(STVTheme.bg.ignoresSafeArea())
                            .navigationTitle("自定义背景")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { showBackground = false } }
                            }
                    }
                    .presentationDetents([.medium, .large])
                }

                DSRow("自定义字体", icon: "textformat",
                      value: fonts.selectedID ?? "系统字体", chevron: true,
                      action: {
                    DS.tick()
                    showFonts = true
                })
                .accessibilityIdentifier("profile.fonts")
                .sheet(isPresented: $showFonts) {
                    NavigationStack {
                        ScrollView { AppFontSettingsView() }
                            .background(STVTheme.bg.ignoresSafeArea())
                            .navigationTitle("自定义字体")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { showFonts = false } }
                            }
                    }
                    .presentationDetents([.medium, .large])
                }

                DSRow("显示设置", icon: "eye",
                      subtitle: "使用天数、生日与 MBTI、佩戴徽章行、观看历史分组",
                      value: stringsSummary, chevron: true,
                      action: {
                    DS.tick()
                    showShowcase = true
                })
                .accessibilityIdentifier("profile.showcase")
            }
        }
        .sheet(isPresented: $showPicker, onDismiss: { editingHex = nil }) {
            AccentPickerSheet(editingHex: editingHex)
        }
        .sheet(isPresented: $showShowcase) { ProfileShowcaseSheet() }
        .dsToast($toast, icon: "info.circle.fill", bottom: 12)
    }

    private var stringsSummary: String {
        let on = profile.showFlagsEnabledCount
        let total = LocalProfileStore.showFlagCount
        return on == total ? "全部显示" : "\(on)/\(total) 显示"
    }

    // MARK: 自定义高亮（一行色点）

    /// 一行色点：智能色 + 预设色 + 自定义色，彩虹圈固定在行末（不随色点滚走）。
    /// 不显示颜色名称文字，选中状态全靠外圈描边 + 对勾；长按可编辑 / 删除 / 恢复默认。
    private var accentRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("自定义高亮")
                .dsFont(14, .medium, role: .body)
                .foregroundStyle(STVTheme.textPrimary)

            HStack(spacing: 6) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            smartDot
                            ForEach(AppAccentStore.presets) { preset in
                                accentDot(preset)
                            }
                            ForEach(accent.customColors, id: \.self) { hex in
                                customAccentDot(hex)
                                    .id(hex)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(height: 48)
                    .onChange(of: accent.customColors) { colors in
                        guard let last = colors.last else { return }
                        // 等新色点渲染完再滚，否则滚不到新位置。
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                proxy.scrollTo(last, anchor: .trailing)
                            }
                        }
                    }
                }

                rainbowButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .accessibilityIdentifier("profile.accent.row")
    }

    private var smartDot: some View {
        Button {
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { accent.selectSmart() }
        } label: {
            dotFace(fill: AppAccentStore.smartFill, on: accent.isSmartSelected, symbol: "wand.and.stars")
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                restoreDefault()
            } label: {
                Label("恢复默认高亮", systemImage: "arrow.counterclockwise")
            }
            .disabled(accent.isDefault)
        }
        .accessibilityLabel("智能高亮，跟随背景图")
        .accessibilityAddTraits(accent.isSmartSelected ? .isSelected : [])
        .accessibilityIdentifier("profile.accent.smart")
    }

    private func accentDot(_ preset: AppAccentStore.Preset) -> some View {
        let on = accent.selectedID == preset.id
        let fill = AppAccentStore.fill(for: preset)
        return Button {
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { accent.select(preset.id) }
        } label: {
            dotFace(fill: fill, on: on)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                restoreDefault()
            } label: {
                Label("恢复默认高亮", systemImage: "arrow.counterclockwise")
            }
            .disabled(accent.isDefault)
        }
        .accessibilityLabel(preset.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("profile.accent.\(preset.id)")
    }

    /// 自定义色块：长按可编辑 / 删除（预设色不提供删除）。
    private func customAccentDot(_ hex: String) -> some View {
        let on = accent.isSelected(hex: hex)
        let fill = AppAccentStore.fill(forHex: hex)
        return Button {
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { accent.selectCustom(hex) }
        } label: {
            dotFace(fill: fill, on: on)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                DS.tick()
                editingHex = hex
                showPicker = true
            } label: {
                Label("编辑颜色", systemImage: "pencil")
            }
            Button(role: .destructive) {
                DS.tick()
                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { accent.deleteCustom(hex) }
            } label: {
                Label("删除这个颜色", systemImage: "trash")
            }
            Divider()
            Button {
                restoreDefault()
            } label: {
                Label("恢复默认高亮", systemImage: "arrow.counterclockwise")
            }
            .disabled(accent.isDefault)
        }
        .accessibilityLabel("自定义色 \(hex)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("profile.accent.custom.\(hex)")
    }

    /// 色点本体：视觉直径 24pt，点击热区 44pt；选中加外圈描边 + 对勾。
    private func dotFace(fill: Color, on: Bool, symbol: String? = nil) -> some View {
        ZStack {
            Circle()
                .fill(fill)
                .overlay { Circle().strokeBorder(STVTheme.cardBorder, lineWidth: 0.8) }
                .frame(width: 24, height: 24)
            if let symbol, !on {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(onColor(for: fill).opacity(0.85))
            }
            if on {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(onColor(for: fill))
            }
        }
        .frame(width: 44, height: 44)
        .overlay {
            if on {
                Circle().strokeBorder(STVTheme.textPrimary, lineWidth: 1.6).frame(width: 31, height: 31)
            }
        }
        .contentShape(Rectangle())
    }

    /// 彩虹圈取色：行末固定入口，达上限时给提示而不是没反应。
    private var rainbowButton: some View {
        Button {
            DS.tick()
            guard accent.canAddCustom else {
                toast = "最多添加 \(AppAccentStore.maxCustomColors) 个自定义颜色，长按色点可删除"
                return
            }
            editingHex = nil
            showPicker = true
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [Color(red: 1, green: 0.23, blue: 0.19), .orange, .yellow,
                                     .green, .cyan, .blue, .purple, Color(red: 1, green: 0.23, blue: 0.19)],
                            center: .center
                        ),
                        lineWidth: 2.4
                    )
                    .frame(width: 24, height: 24)
                Circle()
                    .fill(accent.displayColor)
                    .frame(width: 13, height: 13)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("添加颜色")
        .accessibilityIdentifier("profile.accent.picker")
    }

    private func restoreDefault() {
        DS.tick()
        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { accent.reset() }
    }

    /// 色块上的对勾 / 图标颜色：按底色亮度选黑 / 白，保证对比度。
    private func onColor(for fill: Color) -> Color {
        let style: UIUserInterfaceStyle = (scheme == ColorScheme.dark) ? UIUserInterfaceStyle.dark : UIUserInterfaceStyle.light
        let resolved = UIColor(fill).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        return luma > 0.62 ? Color(white: 0.05) : .white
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
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                theme.visualTheme = option
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(previewBg)
                        .frame(height: 52)
                        .overlay(alignment: .topTrailing) {
                            Circle()
                                .fill(previewAccent.opacity(isGlass ? 0.30 : 0.20))
                                .frame(width: 34, height: 34)
                                .blur(radius: 8)
                                .offset(x: 6, y: -6)
                        }
                        .overlay {
                            if isGlass {
                                HStack(spacing: 6) {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: scheme == .dark
                                                    ? [Color.white.opacity(0.24), Color.white.opacity(0.08)]
                                                    : [Color.white.opacity(0.88), Color.white.opacity(0.45)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .overlay(Capsule().strokeBorder(Color.white.opacity(scheme == .dark ? 0.36 : 0.80), lineWidth: 0.9))
                                        .frame(width: 44, height: 18)
                                    YMDoodleSparkle()
                                        .fill(previewAccent)
                                        .frame(width: 14, height: 14)
                                }
                                .padding(.horizontal, 10)
                            } else {
                                HStack(spacing: 6) {
                                    Capsule()
                                        .fill(scheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.92))
                                        .overlay(
                                            Capsule().strokeBorder(
                                                scheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.20),
                                                style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 3])
                                            )
                                        )
                                        .frame(width: 44, height: 18)
                                    YMDoodleSparkle()
                                        .fill(previewAccent)
                                        .frame(width: 14, height: 14)
                                }
                                .padding(.horizontal, 10)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                HStack(spacing: 4) {
                    Text(option.title)
                        .font(.stv(14, weight: .bold))
                        .foregroundStyle(on ? STVTheme.accent : STVTheme.text)
                    Spacer(minLength: 0)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.stv(15, weight: .semibold))
                        .foregroundStyle(on ? STVTheme.accent : STVTheme.tertiary)
                }

                Text(option.subtitle)
                    .font(.stv(11))
                    .foregroundStyle(STVTheme.secondary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(on ? STVTheme.accentSoft : STVTheme.glass)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(on ? STVTheme.accentLine : STVTheme.hairline, lineWidth: on ? 1.4 : 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.97))
        .accessibilityIdentifier("profile.theme.\(option.rawValue)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct ProfileLinks: View {
    var refreshTick: Int = 0
    @ObservedObject private var gate = SourceGate.shared
    /// Counts of stores that load from disk: read after the first frame instead of while 我的 is being built.
    @State private var counts = Counts()
    private struct Counts: Equatable { var music: String?; var downloads: String?; var plugins: String? }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // 资源管理：下载管理 → 片源管理 → 音乐与音源管理 → 插件
            DSSection("资源管理", separatorInset: 58) {
                DSLinkRow("下载管理", route: Route.downloads, icon: "arrow.down.circle", value: counts.downloads)
                DSLinkRow("片源管理", route: Route.sources, icon: "square.stack.3d.down.right", value: counts.plugins ?? "插件驱动")
                DSLinkRow("音乐与音源管理", route: Route.musicSettings, icon: "music.note.list", value: counts.music)
                DSLinkRow("插件", route: Route.plugins, icon: "puzzlepiece.extension", value: counts.plugins)
            }
            // 与片源管理同一套卡片样式，单独一张卡。
            DSSection(separatorInset: 58) {
                DSLinkRow("内容过滤词表", route: Route.contentFilter, icon: "line.3.horizontal.decrease.circle", value: ContentFilterStore.shared.isDefault ? nil : "已自定义")
                DSLinkRow("开源许可", route: Route.licenses, icon: "doc.text")
            }
        }
        .task(id: refreshTick) {
            await Task.yield()
            let plugins = PluginStore.shared.visiblePlugins.count
            let loggedInCount = MusicStore.shared.sourcePrefs.filter { $0.customCookie?.isEmpty == false }.count
            let musicSrc = MusicStore.shared.enabledOnlineSources.count + MusicStore.shared.nasConfigs.count
            counts = Counts(music: loggedInCount > 0 ? "已登录 \(loggedInCount) · \(musicSrc) 源" : "\(musicSrc) 源",
                            downloads: TGDownloads.shared.visible.isEmpty ? nil : "\(TGDownloads.shared.visible.count)",
                            plugins: plugins > 0 ? "\(plugins) 个" : nil)
        }
    }
}
