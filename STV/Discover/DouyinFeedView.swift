import SwiftUI
import AVFoundation

// MARK: - 数据

/// 抖音平台的全屏视频流数据：频道来自内核 `/channels`，内容来自 `/feed`。
/// 内核没给频道时退回单频道「推荐」，不写死频道清单。
@MainActor
final class DouyinFeedModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case empty
        case failed(String)
    }

    @Published private(set) var channels: [CoreChannelTab] = []
    @Published private(set) var channelId = ""
    @Published private(set) var items: [CoreMediaCard] = []
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var loadingMore = false
    @Published private(set) var signedIn = false

    private let mode: String
    private var cursor = ""
    private var hasMore = true
    private var didStart = false

    init(mode: String) {
        self.mode = mode
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        Task { await bootstrap() }
    }

    func retry() {
        Task { await bootstrap() }
    }

    func selectChannel(_ id: String) {
        guard id != channelId else { return }
        channelId = id
        Task { await load(reset: true) }
    }

    /// 滑到末尾附近时补下一页。
    func loadMoreIfNeeded(currentIndex: Int) {
        guard currentIndex >= items.count - 3, hasMore, !loadingMore else { return }
        Task { await load(reset: false) }
    }

    /// 从搜索 / 作者面板里挑中一条时插到最前面，直接就能看。
    func prepend(_ card: CoreMediaCard) {
        guard !items.contains(where: { $0.id == card.id }) else { return }
        items.insert(card, at: 0)
        phase = .ready
    }

    private func bootstrap() async {
        phase = .loading
        if let state = (try? await CoreModeClient.shared.authState(mode)) ?? nil {
            signedIn = state.signedIn ?? false
        }
        var list: [CoreChannelTab] = []
        if let raw = try? await CoreModeClient.shared.channels(mode) {
            list = raw.filter { ["short_feed", "grid", "shelves"].contains($0.kind ?? "grid") }
            if list.isEmpty { list = raw }
        }
        if list.isEmpty {
            list = [CoreChannelTab(id: "recommend", title: "推荐", kind: "short_feed")]
        }
        channels = list
        if channelId.isEmpty || !list.contains(where: { $0.id == channelId }) {
            channelId = list[0].id
        }
        await load(reset: true)
    }

    private func load(reset: Bool) async {
        if reset {
            cursor = ""
            hasMore = true
            phase = .loading
        } else {
            guard hasMore, !loadingMore else { return }
            loadingMore = true
        }
        do {
            let page = try await CoreModeClient.shared.feed(
                mode,
                channel: channelId,
                cursor: reset ? "" : cursor
            )
            let fresh = page.items ?? []
            if reset {
                items = fresh
            } else {
                let known = Set(items.map(\.id))
                items += fresh.filter { !known.contains($0.id) }
            }
            cursor = page.nextCursor ?? ""
            hasMore = (page.hasMore ?? !cursor.isEmpty) && !fresh.isEmpty
            phase = items.isEmpty ? .empty : .ready
        } catch {
            if reset || items.isEmpty {
                phase = .failed(error.localizedDescription)
            }
            hasMore = false
        }
        loadingMore = false
    }
}

// MARK: - 播放

/// 一屏一个播放器：只负责当前这一条，`AVPlayer` 用内核给的 streamUrl + headers 直接播。
/// 不接项目里的多引擎播放器是有意的——全屏流只需要「播/停/循环/进度」四件事。
final class DouyinPlayback: ObservableObject {
    @Published var isLoading = true
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var failed: String?

    private(set) var player: AVPlayer?
    private var timeObserver: Any?
    private var loopObserver: NSObjectProtocol?
    private var currentId: String?

    deinit {
        teardown()
    }

    func start(id: String, mode: String) {
        if currentId == id, player != nil {
            play()
            return
        }
        currentId = id
        DispatchQueue.main.async { [weak self] in
            self?.isLoading = true
            self?.failed = nil
            self?.progress = 0
        }
        teardown()
        Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await CoreModeClient.shared.play(mode, id: id, episodeIndex: 0, routeID: "")
                guard let text = session.streamUrl, let url = URL(string: text) else {
                    throw ProviderError.invalid("没有拿到播放地址")
                }
                self.attach(url: url, headers: session.headers ?? [:], vertical: session.isVertical ?? true)
            } catch {
                self.currentId = nil
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.isPlaying = false
                    self.failed = error.localizedDescription
                }
            }
        }
    }

    private func attach(url: URL, headers: [String: String], vertical: Bool) {
        var options: [String: Any] = [:]
        if !headers.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .none
        self.player = player
        currentVertical = vertical

        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self, weak item, weak player] time in
            guard let self, let item else { return }
            let total = item.duration.seconds
            if total.isFinite, total > 0 {
                self.progress = max(0, min(1, time.seconds / total))
            }
            self.isLoading = item.status != .readyToPlay
            self.isPlaying = (player?.rate ?? 0) > 0
        }

        DispatchQueue.main.async { self.isLoading = true }
        player.play()
    }

    private(set) var currentVertical = true

    var videoGravity: AVLayerVideoGravity {
        currentVertical ? .resizeAspectFill : .resizeAspect
    }

    func play() {
        player?.play()
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func toggle() {
        if (player?.rate ?? 0) > 0 {
            pause()
        } else {
            play()
        }
    }

    func teardown() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
        loopObserver = nil
        player?.pause()
        player = nil
    }
}

// MARK: - 画面

private final class PlayerHostView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct DouyinVideoSurface: UIViewRepresentable {
    let player: AVPlayer?
    let gravity: AVLayerVideoGravity

    func makeUIView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = gravity
        return view
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        if uiView.playerLayer.videoGravity != gravity {
            uiView.playerLayer.videoGravity = gravity
        }
    }
}

// MARK: - 单屏

private struct DouyinSlide: View {
    let card: CoreMediaCard
    let mode: String
    let active: Bool
    let liked: Bool
    let favorited: Bool
    let accent: Color
    let bottomInset: CGFloat
    var onToggleLike: () -> Void
    var onToggleFavorite: () -> Void
    var onOpenAuthor: () -> Void

    @StateObject private var playback = DouyinPlayback()
    @State private var heartPop = false
    @State private var pausedByUser = false

    private var authorText: String {
        let name = card.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "抖音创作者" : name
    }

    private var titleText: String {
        let text = card.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "无标题" : text
    }

    private var episodeText: String {
        if let total = card.totalEpisodes, total > 1 {
            let current = card.episode ?? 1
            return "第 \(current) 集 / 共 \(total) 集"
        }
        return "单条"
    }

    private var initial: String {
        String(authorText.prefix(1))
    }

    /// 视频宽高比：内核给的是 "9:16" 这种字符串，取不到就返回 nil。
    private var videoAspect: Double? {
        guard let raw = card.aspect?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.contains(":") {
            let parts = raw.split(separator: ":").compactMap { Double($0) }
            guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
            return parts[0] / parts[1]
        }
        return Double(raw)
    }

    /// 完整画面（resizeAspect）且四周留边时，画面不居中而是偏上——抖音的视觉重心在上方。
    /// 上留边占 38%（DouDuo 的 fitTopGapRatio），即画面整体上移 slack 的 12%。铺满时不偏移。
    private func fitBias(in container: CGSize) -> CGFloat {
        guard playback.player != nil, playback.videoGravity == .resizeAspect else { return 0 }
        guard container.height > container.width, container.width > 1 else { return 0 }
        guard let aspect = videoAspect, aspect > 0 else { return 0 }
        let screenAspect = container.width / container.height
        let fittedHeight = aspect > screenAspect ? container.width / aspect : container.height
        let slack = container.height - fittedHeight
        guard slack > 2 else { return 0 }
        return slack * (0.38 - 0.5)
    }

    var body: some View {
        ZStack {
            Color.black
            coverPlaceholder
            if playback.player != nil {
                GeometryReader { videoGeo in
                    DouyinVideoSurface(player: playback.player, gravity: playback.videoGravity)
                        .offset(y: fitBias(in: videoGeo.size))
                }
                .allowsHitTesting(false)
            }
            topFade
            bottomFade
            // 点击层单独一层，压在互动栏下面：按钮优先，点画面才是暂停 / 双击点赞
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    DS.tick()
                    if !liked { onToggleLike() }
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { heartPop = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
                        withAnimation(.easeOut(duration: 0.24)) { heartPop = false }
                    }
                }
                .onTapGesture {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                        guard !heartPop else { return }
                        pausedByUser.toggle()
                        if pausedByUser { playback.pause() } else { playback.play() }
                    }
                }
            progressBar
            centerState
            interactionRail
            infoBlock
            if heartPop {
                Image(systemName: "heart.fill")
                    .font(.system(size: 92, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
                    .transition(.scale(scale: 0.55).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .clipped()
        .task(id: active) {
            if active {
                playback.start(id: card.id, mode: mode)
                pausedByUser = false
            } else {
                playback.pause()
                pausedByUser = false
            }
        }
        .onDisappear { playback.teardown() }
    }

    private var coverPlaceholder: some View {
        GeometryReader { geo in
            Group {
                if let cover = card.cover, let url = URL(string: cover) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            LinearGradient(
                                colors: [Color(white: 0.16), Color(white: 0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
                } else {
                    LinearGradient(
                        colors: [Color(white: 0.16), Color(white: 0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            // 横视频放竖屏时上下会留边：这里不做死黑，用封面模糊铺底，
            // 和抖音一样是「画面外延被虚化」的氛围，而不是一块纯黑。
            .scaleEffect(playback.player == nil ? 1 : 1.14)
            .blur(radius: playback.player == nil ? 0 : 26, opaque: true)
            .saturation(playback.player == nil ? 1 : 0.9)
            // DouDuo 的 DYCoverArt 把封面压到亮度 0.38 再铺底（宁暗勿亮），
            // 不压暗的话上半屏会比画面亮，眼睛老被黑边吸过去。
            .brightness(playback.player == nil ? 0 : -0.34)
            .opacity(playback.player == nil ? 1 : 1)
        }
    }

    /// 底栏上方那条 2pt 的播放进度线（和抖音一致：不显示时长，只给一个位置感）。
    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule()
                    .fill(.white.opacity(0.9))
                    .frame(width: max(0, geo.size.width * CGFloat(playback.progress)))
            }
        }
        .frame(height: 2)
        .padding(.bottom, max(6, bottomInset - 4))
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .opacity(playback.player == nil ? 0 : 1)
    }

    private var topFade: some View {
        LinearGradient(
            colors: [.black.opacity(0.55), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 140)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private var bottomFade: some View {
        LinearGradient(
            colors: [.clear, .black.opacity(0.72)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 300)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var centerState: some View {
        if let failed = playback.failed {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                Text(failed)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        } else if playback.isLoading {
            ProgressView()
                .tint(.white)
        } else if pausedByUser {
            Image(systemName: "play.fill")
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        }
    }

    private var interactionRail: some View {
        VStack(spacing: 9) {
            avatarButton
            railButton(symbol: liked ? "heart.fill" : "heart", active: liked, tint: liked ? accent : .white) {
                onToggleLike()
            }
            railButton(symbol: favorited ? "star.fill" : "star", active: favorited, tint: favorited ? accent : .white) {
                onToggleFavorite()
            }
            shareButton
        }
        .padding(.vertical, 8)
        // DouDuo 的 DYRailCapsule：玻璃胶囊本体 44 宽，外面再套一层 54 的列宽做对齐基准。
        .frame(width: 44)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .frame(width: 54)
        // 互动栏始终贴着文案块的下沿，不能垂直居中（居中会停在画面右侧中部）。
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 12)
        .padding(.bottom, bottomInset)
    }

    private var avatarButton: some View {
        Button {
            DS.tick()
            onOpenAuthor()
        } label: {
            avatarBadge
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看\(authorText)的作品")
    }

    private var avatarBadge: some View {
        ZStack(alignment: .bottom) {
            // 内核的 CoreMediaCard 没有作者头像，只有作者名；拿视频封面冒充头像是假的，
            // 所以这里直接用作者名首字，和作者卡里的头像保持一致。
            avatarFallback
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.94), lineWidth: 1.6))

            Image(systemName: "plus")
                .font(.system(size: 8.5, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Color(red: 1.0, green: 0.23, blue: 0.36), in: Circle())
                .overlay(Circle().stroke(.black.opacity(0.55), lineWidth: 1.4))
                .offset(y: 7)
        }
        .padding(.bottom, 5)
    }

    private var avatarFallback: some View {
        ZStack {
            Circle().fill(LinearGradient(
                colors: [Color(white: 0.92), Color(white: 0.66)],
                startPoint: .top,
                endPoint: .bottom
            ))
            Text(initial)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.black.opacity(0.62))
        }
    }

    private func railButton(symbol: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            DS.tick()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 27, weight: .regular, design: .rounded))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var shareButton: some View {
        if let url = shareURL {
            ShareLink(item: url) {
                Image(systemName: "arrowshape.turn.up.right")
                    .font(.system(size: 27, weight: .regular, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
        } else {
            railButton(symbol: "arrowshape.turn.up.right", active: false, tint: .white) {}
        }
    }

    private var shareURL: URL? {
        if card.id.allSatisfy(\.isNumber), !card.id.isEmpty {
            return URL(string: "https://www.douyin.com/video/\(card.id)")
        }
        return URL(string: "https://www.douyin.com/")
    }

    private var infoBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("@\(authorText)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 5, y: 1)
                .lineLimit(1)

            Text(titleText)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(.white.opacity(0.94))
                .shadow(color: .black.opacity(0.36), radius: 5, y: 1)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .semibold))
                Text("\(episodeText) · 原声")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.86))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12)
        // 给右侧栏让位：栏宽 54 + 离屏右 12 + 一条缝
        .padding(.trailing, 74)
        .padding(.bottom, bottomInset)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: - 全屏流

/// 抖音平台的内容页：竖向翻页的视频流。
/// 底部导航仍然保留（它是唯一出口），所以进度条和信息区都按底栏高度上移。
struct DouyinFeedView: View {
    let platform: DiscoverPlatform
    var onSwitchPlatform: (DiscoverPlatform) -> Void
    var onLogin: () -> Void

    @StateObject private var model: DouyinFeedModel
    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    /// iOS 17 原生分页当前停在哪一条（与 index 互为镜像）。
    @State private var scrollID: String?
    @State private var liked: Set<String> = []
    @State private var favorited: Set<String> = []
    @State private var toast: String?
    @State private var showSearch = false
    @State private var authorTarget: DouyinAuthorTarget?

    @Environment(\.layoutMetrics) private var layout
    @Environment(\.appVisualTheme) private var visualTheme

    @MainActor
    init(platform: DiscoverPlatform,
         onSwitchPlatform: @escaping (DiscoverPlatform) -> Void,
         onLogin: @escaping () -> Void) {
        self.platform = platform
        self.onSwitchPlatform = onSwitchPlatform
        self.onLogin = onLogin
        _model = StateObject(wrappedValue: DouyinFeedModel(mode: platform.mode))
    }

    private var themeIsGlass: Bool { visualTheme == .liquidGlass }
    private var accent: Color { STVTheme.accent }

    /// iPad + 液态玻璃 + iOS 26 时导航是顶部胶囊，底部没有自绘底栏，不需要避让。
    private var usesTopCapsuleNav: Bool {
        if #available(iOS 26.0, *) {
            return layout.isTabletCanvas && visualTheme == .liquidGlass
        }
        return false
    }

    private var bottomBarInset: CGFloat {
        usesTopCapsuleNav ? 0 : (layout.isTabletCanvas ? 96 : 88)
    }

    /// 文案块与互动栏共用的底线（离屏幕底的距离）。
    /// 顶部胶囊导航（iPad + 液态玻璃 + iOS 26）没有底栏，取抖音实机的 92pt；
    /// 有底栏时叠在栏上方，再留一条呼吸位避开 home indicator。
    private var bottomPad: CGFloat {
        usesTopCapsuleNav ? 92 : (bottomBarInset + 26)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.black

                pager(size: geo.size, bottomPad: bottomPad)

                topBar
                    .padding(.top, 8)

                if let toast {
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.black.opacity(0.62), in: Capsule())
                        .padding(.bottom, max(bottomPad + 56, 96))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .sheet(item: $authorTarget) { target in
                DouyinAuthorSheet(platform: platform, author: target.name) { card in
                    authorTarget = nil
                    jump(to: card)
                }
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.start() }
        .onChange(of: model.items.count) { count in
            if index > max(0, count - 1) {
                index = max(0, count - 1)
            }
        }
        .sheet(isPresented: $showSearch) {
            DouyinSearchSheet(platform: platform) { card in
                showSearch = false
                jump(to: card)
            }
        }
    }

    // MARK: 分页

    @ViewBuilder
    private func pager(size: CGSize, bottomPad: CGFloat) -> some View {
        switch model.phase {
        case .loading:
            ProgressView()
                .tint(.white)
                .frame(width: size.width, height: size.height)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text(message)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 44)
                Button {
                    DS.tick()
                    model.retry()
                } label: {
                    Text("重新加载")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                if !model.signedIn {
                    Text("抖音多数内容需要登录后才能取到")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: size.width, height: size.height)
        case .empty:
            VStack(spacing: 10) {
                Image(systemName: "film.stack")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Text("这个频道暂时没有内容")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                Button {
                    DS.tick()
                    model.retry()
                } label: {
                    Text("刷新")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(width: size.width, height: size.height)
        case .ready:
            slides(size: size, bottomPad: bottomPad)
        }
    }

    private func slides(size: CGSize, bottomPad: CGFloat) -> some View {
        Group {
            if #available(iOS 17.0, *) {
                nativePager(size: size, bottomPad: bottomPad)
            } else {
                legacyPager(size: size, bottomPad: bottomPad)
            }
        }
    }

    /// iOS 17+：交给系统分页。`scrollTargetBehavior(.paging)` 自带惯性与吸附曲线，
    /// 比手算 offset 跟手；`scrollPosition` 直接给出当前停在哪一条。
    @available(iOS 17.0, *)
    private func nativePager(size: CGSize, bottomPad: CGFloat) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(model.items, id: \.id) { card in
                    slideView(card: card, active: isActive(card), bottomPad: bottomPad)
                        // 用容器自身高度定页高，不要拿外层 GeometryReader 的 size：
                        // ScrollView 忽略安全区后会比 ZStack 高出底部一段，两者一对不上，
                        // 分页吸附点就错位，滑两下就变成两页各露一半。
                        .containerRelativeFrame(.vertical, alignment: .top)
                        .containerRelativeFrame(.horizontal)
                        .id(card.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrollID)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .ignoresSafeArea()
        .onChange(of: scrollID) { _, id in
            guard let id, let at = model.items.firstIndex(where: { $0.id == id }) else { return }
            index = at
            model.loadMoreIfNeeded(currentIndex: at)
        }
        .onAppear { if scrollID == nil { scrollID = model.items.first?.id } }
    }

    /// iOS 16 兜底：没有 `.scrollTargetBehavior`，退回手算 offset 的吸附。
    private func legacyPager(size: CGSize, bottomPad: CGFloat) -> some View {
        let h = max(size.height, 1)
        return ZStack {
            ForEach(visibleIndices, id: \.self) { i in
                slideView(card: model.items[i], active: i == index && dragOffset == 0, bottomPad: bottomPad)
                    .frame(width: size.width, height: size.height)
                    .offset(y: CGFloat(i - index) * h + dragOffset)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    let dy = value.translation.height
                    // 首尾加阻尼，避免拖出白边
                    if (index == 0 && dy > 0) || (index == model.items.count - 1 && dy < 0) {
                        dragOffset = dy * 0.32
                    } else {
                        dragOffset = dy
                    }
                }
                .onEnded { value in
                    let predicted = value.predictedEndTranslation.height
                    var target = index
                    if predicted < -h * 0.22 { target = min(index + 1, model.items.count - 1) }
                    else if predicted > h * 0.22 { target = max(index - 1, 0) }
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                        index = target
                        dragOffset = 0
                    }
                    model.loadMoreIfNeeded(currentIndex: index)
                }
        )
    }

    private func isActive(_ card: CoreMediaCard) -> Bool {
        guard index >= 0, index < model.items.count else { return false }
        return model.items[index].id == card.id
    }

    private func slideView(card: CoreMediaCard, active: Bool, bottomPad: CGFloat) -> some View {
        DouyinSlide(
            card: card,
            mode: platform.mode,
            active: active,
            liked: liked.contains(card.id),
            favorited: favorited.contains(card.id),
            accent: accent,
            bottomInset: bottomPad,
            onToggleLike: { toggleLike(card.id) },
            onToggleFavorite: { toggleFavorite(card.id) },
            onOpenAuthor: {
                let name = (card.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else {
                    flash("这条没有作者信息")
                    return
                }
                authorTarget = DouyinAuthorTarget(name: name)
            }
        )
    }

    private var visibleIndices: [Int] {
        let count = model.items.count
        guard count > 0 else { return [] }
        let safe = min(max(index, 0), count - 1)
        let lower = max(0, safe - 1)
        let upper = min(count - 1, safe + 1)
        return Array(lower...upper)
    }

    private func jump(to card: CoreMediaCard) {
        if let at = model.items.firstIndex(where: { $0.id == card.id }) {
            index = at
        } else {
            model.prepend(card)
            index = 0
        }
        scrollID = card.id
    }

    private func toggleLike(_ id: String) {
        DS.tick()
        if liked.contains(id) {
            liked.remove(id)
        } else {
            liked.insert(id)
            flash("已点赞")
        }
    }

    private func toggleFavorite(_ id: String) {
        DS.tick()
        if favorited.contains(id) {
            favorited.remove(id)
        } else {
            favorited.insert(id)
            flash("已收藏")
        }
    }

    private func flash(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            withAnimation(.easeIn(duration: 0.2)) { toast = nil }
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                platformMenu
                channelTabs
                Spacer(minLength: 0)
                Button {
                    DS.tick()
                    showSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douyin.search")
            }
            .padding(.horizontal, 12)

            if !model.signedIn && model.phase != .loading {
                Button {
                    DS.tick()
                    onLogin()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "person.crop.circle.badge.exclamationmark")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("未登录，内容可能不全 · 去登录")
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.42), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var platformMenu: some View {
        Menu {
            ForEach(DiscoverPlatform.all) { item in
                Button {
                    guard item.id != platform.id else { return }
                    DS.tick()
                    onSwitchPlatform(item)
                } label: {
                    if item.id == platform.id {
                        Label(item.name, systemImage: "checkmark")
                    } else {
                        Label(item.name, systemImage: item.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: platform.symbol)
                    .font(.system(size: 15, weight: .semibold))
                Text(platform.name)
                    .font(.system(size: 15, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .opacity(0.7)
            }
            .foregroundStyle(themeIsGlass ? Color.white : Color.black.opacity(0.86))
            // 和「发现」里的红果短剧页用同一套规格（AdaptiveChip：图标 15 / 字 15 / 左右 16 / 上下 8），
            // 两页切来切去时胶囊不能忽大忽小。
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(platformMenuBackground)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityIdentifier("douyin.switchPlatform")
    }

    @ViewBuilder
    private var platformMenuBackground: some View {
        if themeIsGlass {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.7))
        } else {
            Capsule()
                .fill(Color(red: 0.957, green: 0.949, blue: 0.925).opacity(0.95))
        }
    }

    private var channelTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(model.channels, id: \.id) { channel in
                    let active = channel.id == model.channelId
                    Button {
                        DS.tick()
                        index = 0
                        model.selectChannel(channel.id)
                    } label: {
                        VStack(spacing: 4) {
                            Text(channel.title)
                                .font(.system(size: active ? 14.5 : 13.5, weight: active ? .heavy : .medium))
                                .foregroundStyle(active ? Color.white : Color.white.opacity(0.66))
                                .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
                            Capsule()
                                .fill(active ? (themeIsGlass ? Color.white : accent) : Color.clear)
                                .frame(width: 16, height: 2.6)
                        }
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: layout.isTabletCanvas ? CGFloat(520) : nil)
        .scrollDisabled(model.channels.count <= 3)
    }
}

// MARK: - 搜索

private struct DouyinSearchSheet: View {
    let platform: DiscoverPlatform
    var onPick: (CoreMediaCard) -> Void

    @State private var keyword = ""
    @State private var results: [CoreMediaCard] = []
    @State private var loading = false
    @State private var failed: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppModalContainer(
            title: "在\(platform.name)里搜",
            cancelTitle: nil,
            confirmTitle: "完成",
            onConfirm: { dismiss() }
        ) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(STVTheme.tertiary)
                    TextField("输入关键词", text: $keyword)
                        .font(.system(size: 14))
                        .submitLabel(.search)
                        .onSubmit { search() }
                    if !keyword.isEmpty {
                        Button {
                            keyword = ""
                            results = []
                            failed = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(STVTheme.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(STVTheme.glass, in: Capsule())
                .overlay(Capsule().stroke(STVTheme.glassBorder, lineWidth: 0.7))

                LazyVStack(spacing: 8) {
                        if loading {
                            ProgressView().tint(STVTheme.accent).padding(.top, 24)
                        } else if let failed {
                            Text(failed)
                                .font(.system(size: 12))
                                .foregroundStyle(STVTheme.tertiary)
                                .padding(.top, 24)
                        } else if results.isEmpty {
                            Text(keyword.isEmpty ? "搜点东西看看" : "没有结果")
                                .font(.system(size: 12.5))
                                .foregroundStyle(STVTheme.tertiary)
                                .padding(.top, 24)
                        } else {
                            ForEach(results, id: \.id) { card in
                                Button {
                                    DS.tick()
                                    onPick(card)
                                } label: {
                                    HStack(spacing: 10) {
                                        AsyncImage(url: URL(string: card.cover ?? "")) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: {
                                            Rectangle().fill(STVTheme.card)
                                        }
                                        .frame(width: 46, height: 62)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(card.title ?? "无标题")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(STVTheme.textPrimary)
                                                .lineLimit(2)
                                            Text(card.author ?? "")
                                                .font(.system(size: 11))
                                                .foregroundStyle(STVTheme.textTertiary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8)
                                    .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(STVTheme.borderSubtle, lineWidth: 0.6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                .padding(.bottom, 12)
            }
            .padding(14)
        }
        .presentationDetents([.medium, .large])
    }

    private func search() {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        loading = true
        failed = nil
        Task {
            do {
                let cards = try await CoreModeClient.shared.search(platform.mode, keyword: term, cursor: "")
                await MainActor.run {
                    results = cards
                    loading = false
                }
            } catch {
                await MainActor.run {
                    failed = error.localizedDescription
                    loading = false
                }
            }
        }
    }
}

// MARK: - 作者

private struct DouyinAuthorTarget: Identifiable {
    let name: String
    var id: String { name }
}

/// 点头像打开的面板：抖音的「作者主页」要专用接口，内核只给了 `search`，
/// 所以这里按作者名找他的作品，找完点一下就翻过去——说明白是「相关作品」，不假装是完整主页。
private struct DouyinAuthorSheet: View {
    let platform: DiscoverPlatform
    let author: String
    var onPick: (CoreMediaCard) -> Void

    @State private var items: [CoreMediaCard] = []
    @State private var loading = true
    @State private var failed: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutMetrics) private var layout

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10),
              count: layout.isTabletCanvas ? 4 : 3)
    }

    var body: some View {
        AppModalContainer(
            title: "作者 · \(author)",
            cancelTitle: nil,
            confirmTitle: "完成",
            onConfirm: { dismiss() }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(STVTheme.accentSoft)
                        Text(String(author.prefix(1)))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(STVTheme.accent)
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(author)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(STVTheme.textPrimary)
                        Text(loading ? "正在找作品…" : (items.isEmpty ? "没找到公开作品" : "\(items.count) 条相关作品"))
                            .font(.system(size: 11))
                            .foregroundStyle(STVTheme.textTertiary)
                    }
                    Spacer(minLength: 0)
                }

                if let failed {
                    Text(failed)
                        .font(.system(size: 12))
                        .foregroundStyle(STVTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                } else if loading {
                    ProgressView()
                        .tint(STVTheme.accent)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                } else if !items.isEmpty {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(items, id: \.id) { card in
                            Button {
                                DS.tick()
                                onPick(card)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Rectangle()
                                        .fill(STVTheme.card)
                                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                        .overlay {
                                            AsyncImage(url: URL(string: card.cover ?? "")) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                Color.clear
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    Text(card.title ?? "无标题")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(STVTheme.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
    }

    private func load() async {
        do {
            let cards = try await CoreModeClient.shared.search(platform.mode, keyword: author, cursor: "")
            await MainActor.run {
                items = cards.filter { ($0.author ?? "").contains(author) }
                if items.isEmpty { items = cards }
                loading = false
            }
        } catch {
            await MainActor.run {
                failed = error.localizedDescription
                loading = false
            }
        }
    }
}
