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
    /// 头像源图与上次的缩放/偏移：再次打开编辑弹窗时直接接着调，不用重选图。
    @Published private(set) var avatarSource: UIImage?
    @Published private(set) var avatarScale: CGFloat
    @Published private(set) var avatarOffset: CGSize

    /// 头像形状（@AppStorage("avatarShape") 同一份 key）。旧版本已删除的形状回落到圆形。
    @Published var avatarShape: AvatarShape {
        didSet {
            UserDefaults.standard.set(avatarShape.rawValue, forKey: Self.shapeKey)
            if avatarShape != .circle { AchievementCenter.shared.note("decor.shape") }
            if !avatarFrame.supports(avatarShape) {
                avatarFrame = avatarShape == .circle ? .solid : .none
            }
        }
    }

    /// 个性标签：1～12 字、去重、最多 8 个。
    @Published private(set) var tags: [String]

    static let shapeKey = "avatarShape"

    /// 头像框（代码框 / 预留插画框），持久化在 UserDefaults；与当前形状不兼容时自动回退。
    @Published var avatarFrame: AvatarFrame {
        didSet {
            UserDefaults.standard.set(avatarFrame.rawValue, forKey: Self.frameKey)
            if avatarFrame != .none { AchievementCenter.shared.note("decor.frame") }
            if !avatarFrame.supports(avatarShape) {
                avatarFrame = avatarShape == .circle ? .solid : .none
                return
            }
        }
    }

    static let frameKey = "stv.profile.avatarFrame"
    private static let scaleKey = "stv.profile.avatarScale"
    private static let offsetXKey = "stv.profile.avatarOffsetX"
    private static let offsetYKey = "stv.profile.avatarOffsetY"
    private static let tagsKey = "stv.profile.tags"
    static let maxTags = 8
    /// 个性签名长度上限（30～50 字之间取 40）。
    static let signatureLimit = 40
    static let tagLimit = 12

    private static var directoryURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }
    /// 展示用头像：已按形状裁好的透明 PNG。
    private static var fileURL: URL? { directoryURL?.appendingPathComponent("STVAvatar.png") }
    private static var legacyURL: URL? { directoryURL?.appendingPathComponent("STVAvatar.jpg") }
    /// 编辑用源图：保留原图，重开弹窗继续调缩放/偏移。
    private static var sourceURL: URL? { directoryURL?.appendingPathComponent("STVAvatarSource.jpg") }

    private init() {
        nickname = UserDefaults.standard.string(forKey: Self.nicknameKey) ?? "我"
        signature = UserDefaults.standard.string(forKey: Self.signatureKey) ?? ""
        let shape = AvatarShape.sanitized(UserDefaults.standard.string(forKey: Self.shapeKey))
        avatarShape = shape
        avatarFrame = AvatarFrame.sanitized(UserDefaults.standard.string(forKey: Self.frameKey), shape: shape)
        let savedScale = UserDefaults.standard.object(forKey: Self.scaleKey) as? Double ?? 1
        avatarScale = CGFloat(min(max(savedScale, 1), 4))
        avatarOffset = CGSize(
            width: UserDefaults.standard.object(forKey: Self.offsetXKey) as? Double ?? 0,
            height: UserDefaults.standard.object(forKey: Self.offsetYKey) as? Double ?? 0
        )
        tags = (UserDefaults.standard.array(forKey: Self.tagsKey) as? [String]) ?? []
        if let saved = UserDefaults.standard.object(forKey: Self.firstLaunchKey) as? Date {
            firstLaunch = saved
        } else {
            firstLaunch = Date()
            UserDefaults.standard.set(firstLaunch, forKey: Self.firstLaunchKey)
        }
        if let url = Self.fileURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        } else if let url = Self.legacyURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        }
        if let url = Self.sourceURL, let data = try? Data(contentsOf: url) {
            avatarSource = UIImage(data: data)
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
        signature = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.signatureLimit))
        if !signature.isEmpty { AchievementCenter.shared.note("identity.signature") }
    }

    // MARK: 个性标签

    @discardableResult
    func addTag(_ raw: String) -> Bool {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty, v.count <= Self.tagLimit, !tags.contains(v), tags.count < Self.maxTags else { return false }
        tags.append(v)
        persistTags()
        AchievementCenter.shared.note("identity.tags")
        return true
    }

    func removeTag(_ tag: String) {
        tags.removeAll { $0 == tag }
        persistTags()
    }

    @discardableResult
    func updateTag(_ old: String, to raw: String) -> Bool {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty, v.count <= Self.tagLimit,
              let index = tags.firstIndex(of: old),
              v == old || !tags.contains(v) else { return false }
        tags[index] = v
        persistTags()
        return true
    }

    private func persistTags() {
        UserDefaults.standard.set(tags, forKey: Self.tagsKey)
    }

    func setAvatar(_ image: UIImage) {
        avatar = image
        AchievementCenter.shared.note("identity.avatar")
        guard let url = Self.fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 透明 PNG：形状外的像素保持透明，小头像不会出现黑边/黑三角。
        if let data = image.pngData() {
            try? data.write(to: url, options: .atomic)
        }
        if let legacy = Self.legacyURL { try? FileManager.default.removeItem(at: legacy) }
    }

    /// 保存一次完整的头像编辑结果：源图、裁剪 PNG、缩放/偏移、形状与头像框。
    func commitAvatar(source: UIImage, croppedPNG: Data?, scale: CGFloat, offset: CGSize,
                      shape: AvatarShape, frame: AvatarFrame) {
        avatarScale = min(max(scale, 1), 4)
        avatarOffset = offset
        UserDefaults.standard.set(Double(avatarScale), forKey: Self.scaleKey)
        UserDefaults.standard.set(Double(offset.width), forKey: Self.offsetXKey)
        UserDefaults.standard.set(Double(offset.height), forKey: Self.offsetYKey)

        avatarShape = shape
        avatarFrame = frame.supports(shape) ? frame : (shape == .circle ? .solid : .none)

        avatarSource = source
        if let url = Self.sourceURL,
           let data = source.jpegData(compressionQuality: 0.95) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }

        if let croppedPNG, let image = UIImage(data: croppedPNG) {
            setAvatar(image)
        } else {
            AchievementCenter.shared.note("identity.avatar")
        }
    }

    /// 只重置图片与裁剪参数，保留形状/头像框。
    func resetAvatarImage() {
        removeAvatar()
        avatarScale = 1
        avatarOffset = .zero
        UserDefaults.standard.set(1.0, forKey: Self.scaleKey)
        UserDefaults.standard.set(0.0, forKey: Self.offsetXKey)
        UserDefaults.standard.set(0.0, forKey: Self.offsetYKey)
    }

    func removeAvatar() {
        avatar = nil
        avatarSource = nil
        for url in [Self.fileURL, Self.legacyURL, Self.sourceURL].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func rename(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        nickname = trimmed.isEmpty ? "我" : trimmed
    }
}

/// 「我的」顶部账号卡：头像（可裁剪 + 换形状）→ 昵称 → 个性标签 → 使用天数。
struct ProfileAccountSection: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @ObservedObject private var center = AchievementCenter.shared
    @Environment(\.layoutMetrics) private var layout
    @State private var editingName = false
    @State private var editingSignature = false
    @State private var draftName = ""
    @State private var draftSignature = ""
    @State private var showAvatar = false
    @State private var toast: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity
            AchievementCardRow()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsCard(24)
        .padding(.horizontal, 16)
        .alert("修改昵称", isPresented: $editingName) {
            TextField("昵称", text: $draftName)
            Button("取消", role: .cancel) {}
            Button("保存") { store.rename(draftName) }
        }
        .sheet(isPresented: $showAvatar) { AvatarEditorSheet() }
        .sheet(isPresented: $editingSignature) { signatureSheet }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
        .accessibilityIdentifier("profile.account")
    }

    // MARK: 左半：头像 + 昵称 + 签名 + 天数

    private var identity: some View {
        HStack(alignment: .center, spacing: 14) {
            avatar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(store.nickname)
                        .dsFont(21, .heavy, relativeTo: .title2)
                        .foregroundStyle(STVTheme.textPrimary)
                        .lineLimit(1)
                    Button {
                        draftName = store.nickname
                        editingName = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.stv(9, weight: .bold))
                            .foregroundStyle(STVTheme.textSecondary)
                            .frame(width: 20, height: 20)
                            .background(STVTheme.glassBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("修改昵称")

                    HStack(spacing: 3) {
                        Circle().fill(STVTheme.success).frame(width: 5, height: 5)
                        Text("本机账号").font(.stv(9, weight: .medium))
                            .foregroundStyle(STVTheme.textSecondary)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(STVTheme.glassBackground, in: Capsule())
                }

                signatureLine

                // 已佩戴徽章：单行横向滚动，放在昵称/个性签名下方，不撑高卡片。
                PinnedBadgesRow()
                    .padding(.top, 1)

                HStack(spacing: 6) {
                    statChip(icon: "calendar", text: "已使用 \(store.daysUsed) 天")
                    if center.streakDays > 1 {
                        statChip(icon: "flame.fill", text: "连续 \(center.streakDays) 天")
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func statChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            Text(text).font(.stv(10, weight: .semibold))
        }
        .foregroundStyle(STVTheme.accentPrimary)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(STVTheme.accentSoft, in: Capsule())
    }

    /// 个性签名：普通次要文本（占位弱化），最多两行，无胶囊无边框。
    private var signatureLine: some View {
        Button {
            DS.tick()
            draftSignature = store.signature
            editingSignature = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(STVTheme.textTertiary)
                Text(store.signature.isEmpty ? "点击添加个性签名..." : store.signature)
                    .font(.stv(12.5))
                    .foregroundStyle(store.signature.isEmpty ? STVTheme.textTertiary : STVTheme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.signature")
    }

    private var signatureSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("个性签名（最多 \(LocalProfileStore.signatureLimit) 字）", text: $draftSignature, axis: .vertical)
                    .font(.stv(15))
                    .lineLimit(1...4)
                    .padding(12)
                    .background(STVTheme.glassBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onChange(of: draftSignature) { v in
                        if v.count > LocalProfileStore.signatureLimit {
                            draftSignature = String(v.prefix(LocalProfileStore.signatureLimit))
                        }
                    }
                HStack {
                    Text("\(draftSignature.count)/\(LocalProfileStore.signatureLimit)")
                        .font(.stv(11)).foregroundStyle(STVTheme.textTertiary)
                    Spacer()
                    if !draftSignature.isEmpty {
                        Button("清空") { draftSignature = "" }
                            .font(.stv(12, weight: .medium))
                            .foregroundStyle(STVTheme.danger)
                    }
                }
                Text("签名会显示在昵称下方，并跟账号一起进 .idjbackup 备份。")
                    .font(.stv(11)).foregroundStyle(STVTheme.textTertiary)
                Spacer()
            }
            .padding(16)
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("个性签名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { editingSignature = false } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.setSignature(draftSignature)
                        AchievementCenter.shared.note("identity.signature")
                        editingSignature = false
                        toast = store.signature.isEmpty ? "已清空签名" : "签名已保存"
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: Avatar

    private var avatar: some View {
        Button {
            DS.tick()
            showAvatar = true
        } label: {
            ZStack(alignment: .bottomTrailing) {
                AvatarView(size: 72)
                Image(systemName: "camera.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(STVTheme.accentOnPrimary)
                    .frame(width: 20, height: 20)
                    .background(STVTheme.accentPrimary, in: Circle())
                    .overlay(Circle().stroke(STVTheme.bgCard, lineWidth: 1.6))
                    .offset(x: -2, y: -2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("更换头像")
        .accessibilityIdentifier("profile.avatar")
        .contextMenu {
            Button("编辑头像") { showAvatar = true }
            if store.avatar != nil {
                Button("恢复默认头像", role: .destructive) { store.removeAvatar() }
            }
        }
    }
}

/// 个性标签编辑：新增 / 改名 / 删除，1～12 字、自动去重。
struct TagsEditorSheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var editing: String?
    @State private var toast: String?

    private var canAdd: Bool {
        let v = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !v.isEmpty && v.count <= LocalProfileStore.tagLimit
            && !store.tags.contains(v) && store.tags.count < LocalProfileStore.maxTags
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        TextField(editing == nil ? "新标签（1～12 字）" : "修改标签", text: $draft)
                            .font(.stv(15))
                            .foregroundStyle(STVTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(STVTheme.glassBackground, in: Capsule())
                            .onSubmit { commit() }
                        Button {
                            commit()
                        } label: {
                            Text(editing == nil ? "添加" : "保存")
                                .font(.stv(14, weight: .semibold))
                                .foregroundStyle(canAdd ? STVTheme.accentOnPrimary : STVTheme.textTertiary)
                                .padding(.horizontal, 14)
                                .frame(height: 42)
                                .background(canAdd ? STVTheme.accentPrimary : STVTheme.glassBackground, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canAdd)
                    }

                    if store.tags.isEmpty {
                        Text("还没有标签。标签会显示在昵称下方，最多 \(LocalProfileStore.maxTags) 个。")
                            .font(.stv(12))
                            .foregroundStyle(STVTheme.textTertiary)
                            .padding(.horizontal, 4)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(store.tags, id: \.self) { tag in
                                HStack(spacing: 10) {
                                    Text(tag)
                                        .font(.stv(15))
                                        .foregroundStyle(STVTheme.textPrimary)
                                    Spacer(minLength: 0)
                                    Button {
                                        editing = tag
                                        draft = tag
                                    } label: {
                                        Text("改名")
                                            .font(.stv(12, weight: .medium))
                                            .foregroundStyle(STVTheme.accentPrimary)
                                    }
                                    .buttonStyle(.plain)
                                    Button(role: .destructive) {
                                        store.removeTag(tag)
                                        if editing == tag { editing = nil; draft = "" }
                                        toast = "已删除"
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.stv(12, weight: .medium))
                                            .foregroundStyle(STVTheme.danger)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 11)
                                .padding(.horizontal, 14)
                                if tag != store.tags.last {
                                    Divider().overlay(STVTheme.divider).padding(.leading, 14)
                                }
                            }
                        }
                        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
                    }
                }
                .padding(16)
            }
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("个性标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
    }

    private func commit() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let editing {
            if store.updateTag(editing, to: value) {
                self.editing = nil
                draft = ""
                toast = "已保存"
            } else {
                toast = "标签重复或超长"
            }
        } else {
            if store.addTag(value) {
                draft = ""
                toast = "已添加"
            } else {
                toast = "标签重复或超长"
            }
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
    @State private var toast: String?

    private var total: Int { DiscoverPlatform.all.count }
    private var signedCount: Int { signed.values.filter { $0 }.count }

    private var subtitle: String {
        guard MyDouyinCoreBuiltin.isLinked else { return "内核未内置，平台账号暂不可用" }
        return signedCount == 0 ? "还没有登录任何平台" : "已登录 \(signedCount)/\(total) 个平台"
    }

    var body: some View {
        Button {
            DS.tick()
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
                    Text("各平台登录态由内核保存在本机，不经过任何服务端。头像、昵称与个性签名请在「我的」账号卡片里编辑。")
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
