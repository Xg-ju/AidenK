import SwiftUI
import PhotosUI
import UIKit

/// 本机账号：昵称、头像源图、归一化裁剪参数与成品图只存在这台设备
/// （Application Support/Avatars + UserDefaults）。头像源图与参数按需进 .idjbackup，不上云。
/// 「账号状态」展示的是各接入平台在内核里的真实登录状态。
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
    /// 主头像：源图 + 归一化裁剪参数重新导出的 512 透明 PNG，不在预览截图上放大。
    @Published private(set) var avatar: UIImage?
    /// 小尺寸缩略图缓存：账号卡片 / 侧栏 / 列表优先用它，避免大图反复解码。
    @Published private(set) var avatarThumb: UIImage?
    /// 编辑源图（压缩后的原图）：再次打开弹窗时基于它无损继续调整。
    @Published private(set) var avatarSource: UIImage?
    /// 归一化裁剪参数：框边长 / 图片短边、框中心 / 图片宽高，改形状再导出不会发糊。
    @Published private(set) var avatarCrop: AvatarCropParams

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

    /// 生日：只记自然日（本地时区）。清空时星座一起消失，所以不单独存星座。
    @Published var birthday: Date? {
        didSet {
            guard birthday != oldValue else { return }
            if let birthday {
                UserDefaults.standard.set(Self.dayFormatter.string(from: birthday), forKey: Self.birthdayKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.birthdayKey)
            }
        }
    }
    /// MBTI：16 型之一，nil = 未设置（不写「MBTI」字样，行内只有一个「·INTP」）。
    @Published var mbti: String? {
        didSet {
            guard mbti != oldValue else { return }
            if let mbti, Self.mbtiTypes.contains(mbti) {
                UserDefaults.standard.set(mbti, forKey: Self.mbtiKey)
            } else {
                mbti = nil
                UserDefaults.standard.removeObject(forKey: Self.mbtiKey)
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
    private static let cropScaleKey = "stv.profile.avatarCropScale"
    private static let cropXKey = "stv.profile.avatarCropX"
    private static let cropYKey = "stv.profile.avatarCropY"
    /// 旧版「正方形视口 + 缩放/偏移」遗留 key，只在首次迁移时读取，之后清掉。
    private static let legacyScaleKey = "stv.profile.avatarScale"
    private static let legacyOffsetXKey = "stv.profile.avatarOffsetX"
    private static let legacyOffsetYKey = "stv.profile.avatarOffsetY"
    private static let avatarFileKey = "stv.profile.avatarFile"
    private static let avatarThumbFileKey = "stv.profile.avatarThumbFile"
    private static let tagsKey = "stv.profile.tags"
    static let maxTags = 8
    /// 个性签名长度上限（30～50 字之间取 40）。
    static let signatureLimit = 40
    static let tagLimit = 12
    private static let birthdayKey = "stv.profile.birthday"
    private static let mbtiKey = "stv.profile.mbti"
    /// 16 型（只用于选择面板，不参与校验之外的逻辑）。
    static let mbtiTypes = ["INTJ","INTP","ENTJ","ENTP","INFJ","INFP","ENFJ","ENFP",
                            "ISTJ","ISFJ","ESTJ","ESFJ","ISTP","ISFP","ESTP","ESFP"]

    private static var directoryURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }
    /// 头像目录：文件名带时间戳（Avatar-<毫秒>.png / -thumb.png），每次保存都是新文件，不会命中旧图缓存。
    private static var avatarDirectory: URL? {
        directoryURL?.appendingPathComponent("Avatars", isDirectory: true)
    }
    /// 编辑源图（压缩后原图），沿用旧文件名，老用户的源图可以继续编辑。
    private static var sourceURL: URL? { directoryURL?.appendingPathComponent("STVAvatarSource.jpg") }
    /// 旧版成品图（裁好的透明 PNG / JPG）：只用于首次迁移。
    private static var legacyAvatarURL: URL? { directoryURL?.appendingPathComponent("STVAvatar.png") }
    private static var legacyAvatarJPEGURL: URL? { directoryURL?.appendingPathComponent("STVAvatar.jpg") }

    private init() {
        nickname = UserDefaults.standard.string(forKey: Self.nicknameKey) ?? "我"
        signature = UserDefaults.standard.string(forKey: Self.signatureKey) ?? ""
        let shape = AvatarShape.sanitized(UserDefaults.standard.string(forKey: Self.shapeKey))
        avatarShape = shape
        avatarFrame = AvatarFrame.sanitized(UserDefaults.standard.string(forKey: Self.frameKey), shape: shape)
        let defaults = UserDefaults.standard
        if let scale = defaults.object(forKey: Self.cropScaleKey) as? Double {
            avatarCrop = AvatarCropParams(
                scale: CGFloat(scale),
                centerX: CGFloat(defaults.object(forKey: Self.cropXKey) as? Double ?? 0.5),
                centerY: CGFloat(defaults.object(forKey: Self.cropYKey) as? Double ?? 0.5)
            )
        } else if let oldScale = defaults.object(forKey: Self.legacyScaleKey) as? Double, oldScale > 0.5 {
            // 旧版是「正方形视口里把图放大 1..4 倍」，换算成新裁剪框约为短边的 1/scale；
            // 旧偏移没法精确对应新坐标系，先居中，源图仍在，用户重开弹窗可以继续调。
            avatarCrop = AvatarCropParams(scale: CGFloat(1 / oldScale))
        } else {
            avatarCrop = .default
        }
        tags = (UserDefaults.standard.array(forKey: Self.tagsKey) as? [String]) ?? []
        if let savedDay = UserDefaults.standard.string(forKey: Self.birthdayKey) {
            birthday = Self.dayFormatter.date(from: savedDay)
        }
        if let savedMBTI = UserDefaults.standard.string(forKey: Self.mbtiKey), Self.mbtiTypes.contains(savedMBTI) {
            mbti = savedMBTI
        }
        if let saved = UserDefaults.standard.object(forKey: Self.firstLaunchKey) as? Date {
            firstLaunch = saved
        } else {
            firstLaunch = Date()
            UserDefaults.standard.set(firstLaunch, forKey: Self.firstLaunchKey)
        }
        let avatarDir = Self.avatarDirectory
        if let name = defaults.string(forKey: Self.avatarFileKey),
           let dir = avatarDir,
           let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
            avatar = UIImage(data: data)
        } else if let url = Self.legacyAvatarURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        } else if let url = Self.legacyAvatarJPEGURL, let data = try? Data(contentsOf: url) {
            avatar = UIImage(data: data)
        }
        if let name = defaults.string(forKey: Self.avatarThumbFileKey),
           let dir = avatarDir,
           let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
            avatarThumb = UIImage(data: data)
        }
        if let url = Self.sourceURL, let data = try? Data(contentsOf: url),
           let image = AvatarImagePipeline.preparedSource(from: data) {
            avatarSource = image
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

    /// `yyyy-MM-dd` 的固定格式（Gregorian + POSIX，避免跟随系统日历/语言变化）。
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 生日文本，例如 2004-01-02。
    var birthdayText: String? {
        birthday.map { Self.dayFormatter.string(from: $0) }
    }

    /// 星座：按生日的月/日实时算，生日一清空就一起没了。
    var zodiac: String? {
        birthday.map { Self.zodiacName(for: $0) }
    }

    static func zodiacName(for date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        // 每月星座起始日：命中的最后一个就是当天所属星座，1/1–1/19 落回摩羯座。
        let starts: [(Int, Int, String)] = [
            (1, 20, "水瓶座"), (2, 19, "双鱼座"), (3, 21, "白羊座"), (4, 20, "金牛座"),
            (5, 21, "双子座"), (6, 22, "巨蟹座"), (7, 23, "狮子座"), (8, 23, "处女座"),
            (9, 23, "天秤座"), (10, 24, "天蝎座"), (11, 23, "射手座"), (12, 22, "摩羯座"),
        ]
        var name = "摩羯座"
        for item in starts where month > item.0 || (month == item.0 && day >= item.1) {
            name = item.2
        }
        return name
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

    // MARK: 头像

    /// 保存一次完整的头像编辑结果：源图 + 归一化裁剪参数 + 形状 + 头像框。
    /// 展示用 512 透明 PNG 与 160 缩略图都用「源图重新渲染」，不是预览截图放大，二次改形状不会发糊。
    func commitAvatar(source: UIImage, crop: AvatarCropParams, shape: AvatarShape, frame: AvatarFrame) {
        let prepared = AvatarImagePipeline.preparedSource(source)
        let clampedCrop = crop.clamped(for: prepared.size)

        avatarShape = shape
        avatarFrame = frame.supports(shape) ? frame : (shape == .circle ? .solid : .none)

        avatarCrop = clampedCrop
        persistCrop(clampedCrop)

        avatarSource = prepared
        persistSource(prepared)

        let full = AvatarImagePipeline.render(prepared, params: clampedCrop, shape: avatarShape,
                                              pixel: AvatarImagePipeline.exportPixel)
        let thumb = AvatarImagePipeline.render(prepared, params: clampedCrop, shape: avatarShape,
                                               pixel: AvatarImagePipeline.thumbPixel)
        publish(full: full, thumb: thumb)
        AchievementCenter.shared.note("identity.avatar")
    }

    /// 「恢复默认头像」：清掉源图、裁剪参数与成品图；形状 / 头像框保持不变。
    func removeAvatar() {
        avatar = nil
        avatarThumb = nil
        avatarSource = nil
        avatarCrop = .default
        persistCrop(.default)

        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.avatarFileKey)
        defaults.removeObject(forKey: Self.avatarThumbFileKey)
        // 旧版正方形视口留下的缩放/偏移 key 一并清掉，不再参与任何计算。
        defaults.removeObject(forKey: Self.legacyScaleKey)
        defaults.removeObject(forKey: Self.legacyOffsetXKey)
        defaults.removeObject(forKey: Self.legacyOffsetYKey)

        if let dir = Self.avatarDirectory { try? FileManager.default.removeItem(at: dir) }
        for url in [Self.legacyAvatarURL, Self.legacyAvatarJPEGURL, Self.sourceURL].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 备份还原：用备份里的源图 + 参数重新渲染，和本机编辑走同一条管线。
    func restoreAvatar(sourceData: Data, crop: AvatarCropParams, shape: AvatarShape, frame: AvatarFrame) {
        guard let image = AvatarImagePipeline.preparedSource(from: sourceData) else { return }
        commitAvatar(source: image, crop: crop, shape: shape, frame: frame)
    }

    /// 备份用源图：优先读已经压缩好的源图文件，避免每次备份重新编码大图。
    var avatarSourceBackupData: Data? {
        if let url = Self.sourceURL, let data = try? Data(contentsOf: url), !data.isEmpty {
            return data
        }
        return avatarSource?.jpegData(compressionQuality: 0.85)
    }

    // MARK: 头像文件

    private func persistCrop(_ crop: AvatarCropParams) {
        let defaults = UserDefaults.standard
        defaults.set(Double(crop.scale), forKey: Self.cropScaleKey)
        defaults.set(Double(crop.centerX), forKey: Self.cropXKey)
        defaults.set(Double(crop.centerY), forKey: Self.cropYKey)
    }

    private func persistSource(_ image: UIImage) {
        guard let url = Self.sourceURL, let data = image.jpegData(compressionQuality: 0.92) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// 写新文件（时间戳命名）+ 更新内存，再清上一版图片：不会命中旧图缓存。
    private func publish(full: UIImage?, thumb: UIImage?) {
        guard let directory = Self.avatarDirectory, let full, let fullData = full.pngData() else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let fullName = "Avatar-\(stamp).png"
        let fullURL = directory.appendingPathComponent(fullName)
        do {
            try fullData.write(to: fullURL, options: .atomic)
        } catch {
            // 写不了新文件就保留上一版，不要把旧图清掉。
            return
        }

        var keep: Set<String> = [fullName]
        let defaults = UserDefaults.standard
        defaults.set(fullName, forKey: Self.avatarFileKey)
        avatar = UIImage(data: fullData) ?? full

        if let thumb, let thumbData = thumb.pngData() {
            let thumbName = "Avatar-\(stamp)-thumb.png"
            let thumbURL = directory.appendingPathComponent(thumbName)
            do {
                try thumbData.write(to: thumbURL, options: .atomic)
                keep.insert(thumbName)
                defaults.set(thumbName, forKey: Self.avatarThumbFileKey)
                avatarThumb = UIImage(data: thumbData) ?? thumb
            } catch {
                // 缩略图写失败：直接复用主图，并清掉可能指向旧文件的 key（旧文件随后会被 prune 删掉）。
                defaults.removeObject(forKey: Self.avatarThumbFileKey)
                avatarThumb = full
            }
        } else {
            defaults.removeObject(forKey: Self.avatarThumbFileKey)
            avatarThumb = full
        }

        pruneAvatarFiles(keeping: keep)
        for url in [Self.legacyAvatarURL, Self.legacyAvatarJPEGURL].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func pruneAvatarFiles(keeping names: Set<String>) {
        guard let directory = Self.avatarDirectory,
              let items = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                       includingPropertiesForKeys: nil) else { return }
        for url in items where !names.contains(url.lastPathComponent) {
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
    @Environment(\.colorScheme) private var scheme
    @State private var editingName = false
    @State private var editingSignature = false
    @State private var draftName = ""
    @State private var draftSignature = ""
    @State private var showAvatar = false
    @State private var showBirthday = false
    @State private var showMBTI = false
    @State private var showShowcase = false
    @State private var toast: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity
            // 主页唯一徽章展示：单行横滑，无佩戴时整行隐藏。
            PinnedBadgesRow()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accountGround, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(STVTheme.cardBorder, lineWidth: 0.8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        // 与设置卡片同一套外部边距（DSSection 也自带 16），宽度和左右对齐一致。
        .padding(.horizontal, 16)
        .alert("修改昵称", isPresented: $editingName) {
            TextField("昵称", text: $draftName)
            Button("取消", role: .cancel) {}
            Button("保存") { store.rename(draftName) }
        }
        .sheet(isPresented: $showAvatar) { AvatarEditorSheet() }
        .sheet(isPresented: $editingSignature) { signatureSheet }
        .sheet(isPresented: $showBirthday) { ProfileBirthdaySheet() }
        .sheet(isPresented: $showMBTI) { ProfileMBTISheet() }
        .sheet(isPresented: $showShowcase) {
            ProfileShowcaseSheet()
        }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
        .accessibilityIdentifier("profile.account")
    }

    /// 账号卡自己的底：比通用卡片更实一点，压住自定义背景，正文不跟背景抢。
    /// 没开自定义背景时只比通用卡片略厚一层，不会变成另一套风格。
    private var accountGround: Color {
        guard STVTheme.backgroundActive else { return STVTheme.bgCard }
        // 自定义背景开启时：比通用卡片更实、深色再压暗一档，正文和数字不会跟背后的图打架。
        return scheme == .dark
            ? Color(red: 0.055, green: 0.055, blue: 0.062).opacity(0.90)
            : Color(red: 0.985, green: 0.982, blue: 0.974).opacity(0.92)
    }

    // MARK: 资料区

    private var identity: some View {
        HStack(alignment: .top, spacing: 14) {
            avatar
            VStack(alignment: .leading, spacing: 7) {
                nameRow
                signatureLine
                traitsRow
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        // 资料区空白处（按钮以外）进统一「个人资料与展示设置」。
        .onTapGesture {
            DS.tick()
            showShowcase = true
        }
    }

    /// 昵称 + 编辑 + 天数：宽屏一行，窄屏自动折成两行，昵称过长省略、编辑按钮永远在。
    private var nameRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                nicknameText
                nameEditButton
                statChips
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    nicknameText
                    nameEditButton
                }
                statChips
            }
        }
    }

    private var nicknameText: some View {
        Text(store.nickname)
            .dsFont(23, .heavy, relativeTo: .title2)
            .foregroundStyle(STVTheme.textPrimary)
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.85)
            .layoutPriority(1)
    }

    private var nameEditButton: some View {
        Button {
            draftName = store.nickname
            editingName = true
        } label: {
            Image(systemName: "pencil")
                .font(.stv(10, weight: .bold))
                .foregroundStyle(STVTheme.textSecondary)
                .frame(width: 22, height: 22)
                .background(STVTheme.glassBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("修改昵称")
    }

    /// 使用天数 / 连续天数：小字轻胶囊，紧贴昵称，不抢主视觉。
    private var statChips: some View {
        HStack(spacing: 5) {
            statChip(icon: "calendar", text: "已使用", number: "\(store.daysUsed)", unit: "天")
            if center.streakDays > 1 {
                statChip(icon: "flame.fill", text: "连续", number: "\(center.streakDays)", unit: "天")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func statChip(icon: String, text: String, number: String, unit: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8.5, weight: .semibold))
            Text(text).font(.system(size: 10))
            Text(number).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
            Text(unit).font(.system(size: 10))
        }
        .foregroundStyle(STVTheme.accentPrimary)
        .padding(.horizontal, 6).padding(.vertical, 2.5)
        .background(STVTheme.accentSoft, in: Capsule())
        .lineLimit(1)
    }

    /// 个性签名：普通次要文本（占位弱化），最多两行，无胶囊无边框、不带装饰引号。
    private var signatureLine: some View {
        Button {
            DS.tick()
            draftSignature = store.signature
            editingSignature = true
        } label: {
            Text(store.signature.isEmpty ? "点击添加个性签名..." : store.signature)
                .dsFont(13, role: .body)
                .foregroundStyle(store.signature.isEmpty ? STVTheme.textTertiary : STVTheme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.signature")
    }

    /// 生日 + 星座 + MBTI 合并成一行：`🎂 2004-01-02 摩羯座·INTP`。
    /// 没设的那一半退化成弱化的「+ 生日 / + MBTI」，点了各自去编辑。
    private var traitsRow: some View {
        HStack(spacing: 6) {
            if let day = store.birthdayText {
                Button {
                    DS.tick()
                    showBirthday = true
                } label: {
                    HStack(spacing: 5) {
                        Text("🎂").font(.system(size: 11))
                        Text(day).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        if let zodiac = store.zodiac {
                            Text(zodiac).font(.system(size: 11.5))
                        }
                    }
                    .foregroundStyle(STVTheme.textSecondary)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.birthday")
            } else {
                weakTraitsButton("+ 添加生日") { showBirthday = true }
                    .accessibilityIdentifier("profile.birthday.add")
            }

            if let mbti = store.mbti {
                Button {
                    DS.tick()
                    showMBTI = true
                } label: {
                    Text("\(store.birthdayText == nil ? "" : "·")\(mbti)")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(STVTheme.textSecondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.mbti")
            } else {
                weakTraitsButton("+ MBTI") { showMBTI = true }
                    .accessibilityIdentifier("profile.mbti.add")
            }
            Spacer(minLength: 0)
        }
    }

    private func weakTraitsButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            DS.tick()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(STVTheme.textTertiary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(STVTheme.glassBackground, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
