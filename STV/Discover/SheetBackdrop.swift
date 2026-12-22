import SwiftUI
import UIKit

/// 给所有系统 presentation（sheet / fullScreenCover）铺同一套自定义背景。
///
/// 为什么不逐个 `.sheet` 改：
/// 1. presentation 是独立层级，根视图最底层那张背景图不会透进来，业务里几十个 sheet 逐个改容易漏；
/// 2. 背景如果写进页面内容，就会参与该页面的尺寸/位置计算 —— 这里刻意把它插成 presented 视图的
///    最底层 subview，只负责显示，不参与任何 SwiftUI 布局。
///
/// 只在「启用背景且确实有图」时工作，其余时候不动任何 view 的属性。
@MainActor
final class SheetBackdrop {
    static let shared = SheetBackdrop()

    private weak var hostWindow: UIWindow?
    private var ticker: Timer?

    private var enabled = false
    private var image: UIImage?
    private var blur: Double = 0
    private var dim: Double = 0.18
    private var dark = false

    /// 当前挂着的背景层，以及它所在 VC 原本的底色（关闭时要还回去，不能把别人的 view 永久改透明）。
    private weak var currentVC: UIViewController?
    private var currentView: BackdropView?
    private var originalColor: UIColor?
    private var originalOpaque = true

    // MARK: 由 SwiftUI 侧驱动

    func update(window: UIWindow?, enabled: Bool, image: UIImage?, blur: Double, dim: Double, dark: Bool) {
        self.enabled = enabled
        self.image = image
        self.blur = blur
        self.dim = dim
        self.dark = dark
        // 探针偶尔拿不到 window（0 尺寸视图在 SwiftUI 里可能不参与布局）；
        // 兜底取 key window，避免「开了背景但弹层还是老底色」这种假成功。
        if let window, hostWindow !== window {
            hostWindow = window
        } else if hostWindow == nil {
            hostWindow = Self.keyWindow()
        }
        if enabled {
            startTicking()
        } else {
            stopTicking()
            removeCurrent()
            return
        }
        refresh()
    }

    // MARK: 内部

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    private func startTicking() {
        guard ticker == nil else { return }
        // sheet 的弹出不会通知到根视图，只能低频轮询 presentation 链；0.35s 足够跟手，开销可忽略。
        let t = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    private func refresh() {
        guard enabled, let image else { removeCurrent(); return }
        guard let top = topPresented() else { removeCurrent(); return }
        // 只处理「卡片式弹层」（iPad 的 formSheet、iPhone 的 pageSheet）。
        // 全屏 cover 分两种：透明对话框（要能看到它后面的页面）和阅读器/播放器（自带底色），
        // 往里塞背景会把原本的层级关系改坏，所以一律不动。
        let style = top.modalPresentationStyle
        guard style == .formSheet || style == .pageSheet else { removeCurrent(); return }

        if let currentVC, currentVC === top, let currentView {
            currentView.apply(image: image, blur: blur, dim: dim, dark: dark)
            if currentView.superview !== top.view { top.view.insertSubview(currentView, at: 0) }
            currentView.frame = top.view.bounds
            return
        }

        removeCurrent()

        let bd = BackdropView(image: image, blur: blur, dim: dim, dark: dark)
        bd.frame = top.view.bounds
        bd.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bd.isUserInteractionEnabled = false
        top.view.insertSubview(bd, at: 0)
        originalColor = top.view.backgroundColor
        originalOpaque = top.view.isOpaque
        // presentation 自带的不透明底会盖住这张图，先让出去；内容里自己的半透明卡片照常叠在上面。
        top.view.backgroundColor = .clear
        top.view.isOpaque = false
        // sheet 里常包一层 NavigationStack，它自带的 UINavigationController 底色（深色下是纯黑）
        // 同样会挡住背景。清到底色的只有 UIKit 容器，SwiftUI 画的底色不受影响。
        clearUIKitBackdrops(in: top, depth: 0)
        currentVC = top
        currentView = bd
    }

    private func clearUIKitBackdrops(in vc: UIViewController, depth: Int) {
        guard depth < 4 else { return }
        for child in vc.children {
            guard child is UINavigationController || child is UITabBarController else {
                clearUIKitBackdrops(in: child, depth: depth + 1)
                continue
            }
            if child.isViewLoaded {
                child.view.backgroundColor = .clear
                child.view.isOpaque = false
            }
            clearUIKitBackdrops(in: child, depth: depth + 1)
        }
    }

    private func removeCurrent() {
        if let vc = currentVC {
            vc.view.backgroundColor = originalColor
            vc.view.isOpaque = originalOpaque
        }
        currentView?.removeFromSuperview()
        currentView = nil
        currentVC = nil
        originalColor = nil
        originalOpaque = true
    }

    /// 沿 presentation 链取最顶上那个被呈现的控制器（不含 alert 之类的系统容器）。
    private func topPresented() -> UIViewController? {
        guard var vc = hostWindow?.rootViewController else { return nil }
        var depth = 0
        while let next = vc.presentedViewController, depth < 8 {
            vc = next
            depth += 1
        }
        return depth > 0 ? vc : nil
    }
}

/// 背景本体：图片铺满 + 薄材质模糊 + 压暗，和主页面 `AppBackgroundLayer` 的层级顺序一致。
private final class BackdropView: UIView {
    private let imageView = UIImageView()
    private let blurView = UIVisualEffectView(effect: nil)
    private let dimView = UIView()

    init(image: UIImage, blur: Double, dim: Double, dark: Bool) {
        super.init(frame: .zero)
        clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)
        addSubview(blurView)
        addSubview(dimView)
        apply(image: image, blur: blur, dim: dim, dark: dark)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        blurView.frame = bounds
        dimView.frame = bounds
    }

    func apply(image: UIImage, blur: Double, dim: Double, dark: Bool) {
        imageView.image = image
        // 0 就是「不要模糊」，否则薄材质也会平白糊一层。
        let style: UIBlurEffect.Style = dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
        blurView.effect = blur > 0.5 ? UIBlurEffect(style: style) : nil
        dimView.backgroundColor = UIColor.black.withAlphaComponent(dim * (dark ? 1.0 : 0.8))
    }
}

/// 挂在根视图里，把 window、背景图与参数同步给 `SheetBackdrop`。
/// 自身不可见、不参与布局，只做一个「window 探针」。
struct SheetBackdropProbe: UIViewRepresentable {
    var enabled: Bool
    var image: UIImage?
    var blur: Double
    var dim: Double
    var dark: Bool

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        // 用 alpha 而不是 isHidden：hidden 的视图在 SwiftUI 里可能连 layout 都不跑，
        // 探针就永远等不到 window；alpha≈0 仍参与布局、不参与绘制。
        v.alpha = 0.01
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onWindow = { window in
            Task { @MainActor in
                SheetBackdrop.shared.update(
                    window: window,
                    enabled: enabled,
                    image: image,
                    blur: blur,
                    dim: dim,
                    dark: dark
                )
            }
        }
        view.sync()
    }

    final class ProbeView: UIView {
        var onWindow: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            sync()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            sync()
        }

        func sync() { onWindow?(window) }
    }
}
