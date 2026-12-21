import SwiftUI
import PhotosUI
import UIKit

/// 本机账号：头像和昵称只存在这台设备（Application Support/STVAvatar.jpg + UserDefaults），
/// 不进备份、不上云。「账号状态」展示的是各接入平台在内核里的真实登录状态。
final class LocalProfileStore: ObservableObject {
    static let shared = LocalProfileStore()

    private static let nicknameKey = "stv.profile.nickname"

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
        if let url = Self.fileURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        }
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

/// 「我的」顶部的账号卡：头像可自定义上传，下面直接显示各平台登录状态。
struct ProfileAccountSection: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @StateObject private var status = DiscoverStatusStore()
    @State private var picker: PhotosPickerItem?
    @State private var loginPlatform: DiscoverPlatform?
    @State private var signed: [String: Bool] = [:]
    @State private var editingName = false
    @State private var draftName = ""
    @State private var toast: String?

    private var signedCount: Int { signed.values.filter { $0 }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(STVTheme.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("修改昵称")
                    }
                    Text(MyDouyinCoreBuiltin.isLinked
                         ? (signedCount == 0 ? "还没有登录任何平台" : "已登录 \(signedCount) 个平台")
                         : "内核未内置，平台账号不可用")
                        .dsFont(13, relativeTo: .footnote)
                        .foregroundStyle(STVTheme.secondary)
                    Text("本机账号 · 头像与昵称只存在这台设备")
                        .dsFont(11, relativeTo: .caption2)
                        .foregroundStyle(STVTheme.tertiary)
                }
                Spacer(minLength: 0)
            }

            platformRow
        }
        .padding(14)
        .dsCard(24)
        .task { await refreshAuth() }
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
        .sheet(item: $loginPlatform) { platform in
            CoreLoginSheet(platform: platform)
                .onDisappear { Task { await refreshAuth() } }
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
                    .font(.system(size: 10, weight: .semibold))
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

    // MARK: Platforms

    private var platformRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DiscoverPlatform.all) { platform in
                    let state = status.state(platform.mode)
                    let isSigned = signed[platform.mode] ?? false
                    Button {
                        guard platform.supportsCookieLogin, !isSigned else { return }
                        DS.tick()
                        loginPlatform = platform
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isSigned ? STVTheme.ok : STVTheme.tertiary.opacity(0.5))
                                .frame(width: 6, height: 6)
                            Text(platform.name)
                                .dsFont(12.5, .medium, relativeTo: .caption)
                                .foregroundStyle(STVTheme.text)
                            if !isSigned && platform.supportsCookieLogin {
                                Text("登录")
                                    .dsFont(11, .semibold, relativeTo: .caption2)
                                    .foregroundStyle(platform.tint)
                            } else if state == .notLinked {
                                Text("未内置")
                                    .dsFont(11, relativeTo: .caption2)
                                    .foregroundStyle(STVTheme.tertiary)
                            } else if !platform.supportsCookieLogin {
                                Text("免登录")
                                    .dsFont(11, relativeTo: .caption2)
                                    .foregroundStyle(STVTheme.tertiary)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(STVTheme.glass, in: Capsule())
                        .overlay(Capsule().stroke(STVTheme.glassBorder, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.account.\(platform.id)")
                }
            }
        }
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
