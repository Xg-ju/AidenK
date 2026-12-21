import SwiftUI
import PhotosUI
import UIKit

/// 本机账号：头像和昵称只存在这台设备（Application Support/STVAvatar.jpg + UserDefaults），
/// 不进备份、不上云。「账号状态」展示的是各接入平台在内核里的真实登录状态。
final class LocalProfileStore: ObservableObject {
    static let shared = LocalProfileStore()

    private static let nicknameKey = "stv.profile.nickname"
    private static let signatureKey = "stv.profile.signature"
    private static let firstLaunchKey = "stv.profile.firstLaunch"

    /// 个性化签名：显示在「我的」平台账号卡片的那行副标题上。
    @Published var signature: String {
        didSet { UserDefaults.standard.set(signature, forKey: Self.signatureKey) }
    }
    /// 首次启动日期：本地记录，「已使用 N 天」按自然日算。
    @Published private(set) var firstLaunch: Date

    @Published var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: Self.nicknameKey) }
    }
    @Published private(set) var avatar: UIImage?

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("STVAvatar.jpg")
    }

    private init() {
        nickname = UserDefaults.standard.string(forKey: Self.nicknameKey) ?? "我"
        signature = UserDefaults.standard.string(forKey: Self.signatureKey) ?? ""
        if let saved = UserDefaults.standard.object(forKey: Self.firstLaunchKey) as? Date {
            firstLaunch = saved
        } else {
            firstLaunch = Date()
            UserDefaults.standard.set(firstLaunch, forKey: Self.firstLaunchKey)
        }
        if let url = Self.fileURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        }
    }

    /// 使用天数，从首次启动当天算起，最少 1 天。
    var daysUsed: Int {
        let cal = Calendar.current
        let from = cal.startOfDay(for: firstLaunch)
        let to = cal.startOfDay(for: Date())
        let days = cal.dateComponents([.day], from: from, to: to).day ?? 0
        return max(1, days + 1)
    }

    func setSignature(_ value: String) {
        signature = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setAvatar(_ image: UIImage) {
        avatar = image
        guard let url = Self.fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = image.jpegData(compressionQuality: 0.9) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func removeAvatar() {
        avatar = nil
        if let url = Self.fileURL { try? FileManager.default.removeItem(at: url) }
    }

    func rename(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        nickname = trimmed.isEmpty ? "我" : trimmed
    }
}

/// 「我的」顶部的账号卡：头像可自定义上传，昵称与个性签名都在这里。
struct ProfileAccountSection: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @State private var picker: PhotosPickerItem?
    @State private var editingName = false
    @State private var draftName = ""
    @State private var toast: String?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            avatar
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(store.nickname)
                        .dsFont(19, .bold, relativeTo: .title3)
                        .foregroundStyle(STVTheme.text)
                    Button {
                        draftName = store.nickname
                        editingName = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.stv(12, weight: .semibold))
                            .foregroundStyle(STVTheme.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("修改昵称")
                }
                if !store.signature.isEmpty {
                    Text(store.signature)
                        .dsFont(13, relativeTo: .footnote)
                        .foregroundStyle(STVTheme.secondary)
                        .lineLimit(2)
                }
                Text("本机账号 · 头像与昵称只存在这台设备")
                    .dsFont(11, relativeTo: .caption2)
                    .foregroundStyle(STVTheme.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .dsCard(24)
        .padding(.horizontal, 16)
        .onChange(of: picker) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await MainActor.run {
                        store.setAvatar(image)
                        toast = "头像已更新"
                    }
                }
            }
        }
        .alert("修改昵称", isPresented: $editingName) {
            TextField("昵称", text: $draftName)
            Button("取消", role: .cancel) {}
            Button("保存") { store.rename(draftName) }
        }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
        .accessibilityIdentifier("profile.account")
    }

    // MARK: Avatar

    private var avatar: some View {
        PhotosPicker(selection: $picker, matching: .images, photoLibrary: .shared()) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let image = store.avatar {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        LinearGradient(colors: [STVTheme.accent.opacity(0.85), STVTheme.accent.opacity(0.35)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(
                                Text(String(store.nickname.prefix(1)))
                                    .dsFont(26, .heavy, relativeTo: .title)
                                    .foregroundStyle(STVTheme.onAccent)
                            )
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .overlay(Circle().stroke(STVTheme.cardBorder, lineWidth: 0.8))

                Image(systemName: "camera.fill")
                    .font(.stv(10, weight: .semibold))
                    .foregroundStyle(STVTheme.onAccent)
                    .frame(width: 22, height: 22)
                    .background(STVTheme.accent, in: Circle())
                    .overlay(Circle().stroke(STVTheme.card, lineWidth: 2))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("更换头像")
        .accessibilityIdentifier("profile.avatar")
        .contextMenu {
            if store.avatar != nil {
                Button("移除头像", role: .destructive) { store.removeAvatar() }
            }
            Button("从相册选择") { picker = nil }
        }
    }
}

/// 「我的」页的平台账号卡：位置在「片源插件账号」上方。
/// 副标题那行就是个性签名（没写签名时显示「已登录 x/8 个平台 · 已使用 x 天」）。
struct PlatformAccountsCard: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @StateObject private var status = DiscoverStatusStore()
    @State private var signed: [String: Bool] = [:]
    @State private var loginPlatform: DiscoverPlatform?
    @State private var showManage = false
    @State private var draftSignature = ""
    @State private var toast: String?

    private var total: Int { DiscoverPlatform.all.count }
    private var signedCount: Int { signed.values.filter { $0 }.count }

    private var subtitle: String {
        if !store.signature.isEmpty { return store.signature }
        guard MyDouyinCoreBuiltin.isLinked else { return "内核未内置，平台账号暂不可用" }
        return "已登录 \(signedCount)/\(total) 个平台"
    }

    var body: some View {
        Button {
            DS.tick()
            draftSignature = store.signature
            showManage = true
        } label: {
            HStack(spacing: 12) {
                IconWell(systemName: "person.2.badge.key", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text("平台账号")
                        .dsFont(16, .semibold, relativeTo: .headline)
                        .foregroundStyle(STVTheme.text)
                    Text(subtitle)
                        .dsFont(12, relativeTo: .caption)
                        .foregroundStyle(STVTheme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("已使用 \(store.daysUsed) 天")
                    .dsFont(11, relativeTo: .caption2)
                    .foregroundStyle(STVTheme.tertiary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.stv(13, weight: .semibold))
                    .foregroundStyle(STVTheme.tertiary)
            }
            .padding(14)
            .dsCard(20)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .task { await refreshAuth() }
        .sheet(isPresented: $showManage) { manageSheet }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
        .accessibilityIdentifier("profile.platformAccounts")
    }

    // MARK: Sheet

    private var manageSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    signatureEditor
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("平台登录")
                                .dsFont(13, .semibold, relativeTo: .footnote)
                                .foregroundStyle(STVTheme.secondary)
                            Spacer()
                            Text("已登录 \(signedCount)/\(total)")
                                .dsFont(12, relativeTo: .caption2)
                                .foregroundStyle(STVTheme.tertiary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                            ForEach(DiscoverPlatform.all) { platform in
                                platformTile(platform)
                            }
                        }
                    }
                    Text("头像、昵称与签名只存在这台设备；各平台登录态由内核保存在本机，不经过任何服务端。")
                        .dsFont(11, relativeTo: .caption2)
                        .foregroundStyle(STVTheme.tertiary)
                }
                .padding(16)
            }
            .background(STVTheme.bg.ignoresSafeArea())
            .navigationTitle("平台账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { showManage = false } }
            }
            .sheet(item: $loginPlatform) { platform in
                CoreLoginSheet(platform: platform)
                    .onDisappear { Task { await refreshAuth() } }
            }
        }
    }

    private var signatureEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("个性签名")
                .dsFont(13, .semibold, relativeTo: .footnote)
                .foregroundStyle(STVTheme.secondary)
            HStack(spacing: 10) {
                TextField("写点什么，显示在平台账号卡片上", text: $draftSignature)
                    .dsFont(14, relativeTo: .subheadline)
                    .submitLabel(.done)
                    .onSubmit(saveSignature)
                    .onChange(of: draftSignature) { value in
                        if value.count > 40 { draftSignature = String(value.prefix(40)) }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(STVTheme.glassBorder, lineWidth: 0.7))
                Button(action: saveSignature) {
                    Text("保存")
                        .dsFont(14, .semibold, relativeTo: .subheadline)
                        .foregroundStyle(STVTheme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(STVTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if !store.signature.isEmpty {
                Button {
                    store.setSignature("")
                    draftSignature = ""
                    DS.tick()
                    toast = "已清除签名"
                } label: {
                    Text("清除签名")
                        .dsFont(12, relativeTo: .caption)
                        .foregroundStyle(STVTheme.accentWarm)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func platformTile(_ platform: DiscoverPlatform) -> some View {
        let isSigned = signed[platform.mode] ?? false
        let linked = status.state(platform.mode) != .notLinked
        return Button {
            guard platform.supportsCookieLogin, !isSigned else { return }
            DS.tick()
            loginPlatform = platform
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isSigned ? STVTheme.ok : platform.tint.opacity(0.85))
                        .frame(width: 8, height: 8)
                    Text(platform.name)
                        .dsFont(14, .medium, relativeTo: .subheadline)
                        .foregroundStyle(STVTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(isSigned ? "已登录" : (platform.supportsCookieLogin ? (linked ? "点此登录" : "未内置") : "免登录"))
                    .dsFont(11, relativeTo: .caption2)
                    .foregroundStyle(isSigned ? STVTheme.ok : STVTheme.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(STVTheme.glassBorder, lineWidth: 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.platform.\(platform.id)")
    }

    private func saveSignature() {
        store.setSignature(draftSignature)
        draftSignature = store.signature
        DS.tick()
        toast = store.signature.isEmpty ? "已清除签名" : "签名已保存"
    }

    @MainActor
    private func refreshAuth() async {
        guard MyDouyinCoreBuiltin.isLinked else { return }
        var map: [String: Bool] = [:]
        for platform in DiscoverPlatform.all {
            if let state = try? await CoreModeClient.shared.authState(platform.mode),
               let value = state.signedIn {
                map[platform.mode] = value
            }
        }
        signed = map
        await status.refresh()
    }
}
