import SwiftUI
import PhotosUI
import UIKit

// MARK: - 头像形状（5 种，均为单一闭合 Path）

enum AvatarShape: String, CaseIterable, Identifiable {
    case circle, rounded, flower, heart, diamond

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return "圆形"
        case .rounded: return "圆角方形"
        case .flower: return "花朵形"
        case .heart: return "爱心形"
        case .diamond: return "菱形"
        }
    }

    var symbol: String {
        switch self {
        case .circle: return "circle"
        case .rounded: return "app"
        case .flower: return "camera.macro"
        case .heart: return "heart"
        case .diamond: return "diamond"
        }
    }

    /// 兼容旧版本存下的方形 / 椭圆 / 星星 / 六边形 / 八边形 / 气泡：统一回落到圆形。
    static func sanitized(_ raw: String?) -> AvatarShape {
        guard let raw, let value = AvatarShape(rawValue: raw) else { return .circle }
        return value
    }
}

/// 头像裁剪蒙版：每种形状只产出一条闭合路径，描边时不会出现内部交叉线。
struct AvatarMaskShape: Shape {
    var kind: AvatarShape

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        let cx = rect.midX, cy = rect.midY

        switch kind {
        case .circle:
            p.addEllipse(in: rect)

        case .rounded:
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: min(w, h) * 0.28, height: min(w, h) * 0.28),
                             style: .continuous)

        case .flower:
            // 6 瓣：外半径与内半径交替，用二次贝塞尔连成平滑花边。
            let petals = 6
            let outer = min(w, h) * 0.5
            let inner = outer * 0.72
            for i in 0..<(petals * 2) {
                let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / CGFloat(petals)
                let r = i % 2 == 0 ? outer : inner
                let pt = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
                if i == 0 {
                    p.move(to: pt)
                } else {
                    let prevAngle = -CGFloat.pi / 2 + CGFloat(i - 1) * .pi / CGFloat(petals)
                    let mid = (angle + prevAngle) / 2
                    let controlR = (r + inner) / 2 * 1.12
                    let control = CGPoint(x: cx + cos(mid) * controlR, y: cy + sin(mid) * controlR)
                    p.addQuadCurve(to: pt, control: control)
                }
            }
            p.closeSubpath()

        case .heart:
            p.move(to: CGPoint(x: cx, y: rect.maxY))
            p.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + h * 0.29),
                       control1: CGPoint(x: cx - w * 0.19, y: rect.maxY - h * 0.18),
                       control2: CGPoint(x: rect.minX, y: rect.minY + h * 0.55))
            p.addCurve(to: CGPoint(x: cx, y: rect.minY + h * 0.24),
                       control1: CGPoint(x: rect.minX, y: rect.minY + h * 0.02),
                       control2: CGPoint(x: cx - w * 0.12, y: rect.minY + h * 0.02))
            p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.29),
                       control1: CGPoint(x: cx + w * 0.12, y: rect.minY + h * 0.02),
                       control2: CGPoint(x: rect.maxX, y: rect.minY + h * 0.02))
            p.addCurve(to: CGPoint(x: cx, y: rect.maxY),
                       control1: CGPoint(x: rect.maxX, y: rect.minY + h * 0.55),
                       control2: CGPoint(x: cx + w * 0.19, y: rect.maxY - h * 0.18))
            p.closeSubpath()

        case .diamond:
            p.move(to: CGPoint(x: cx, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: cy))
            p.addLine(to: CGPoint(x: cx, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: cy))
            p.closeSubpath()
        }

        return p
    }
}

// MARK: - 头像框

/// 头像框：通用描边（所有形状可用）+ 各形状专属框（只在该形状下出现）。
enum AvatarFrame: String, CaseIterable, Identifiable {
    // 通用
    case none, solid, dashed, double, gradient, corner
    // 形状专属
    case circleRing, roundedFrame, floral, heart, diamond

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无边框"
        case .solid: return "实线"
        case .dashed: return "虚线"
        case .double: return "双层"
        case .gradient: return "渐变"
        case .corner: return "角标"
        case .circleRing: return "圆环框"
        case .roundedFrame: return "圆角方框"
        case .floral: return "花朵框"
        case .heart: return "爱心框"
        case .diamond: return "菱形框"
        }
    }

    /// 通用描边：不受形状限制。
    var isGeneric: Bool {
        switch self {
        case .none, .solid, .dashed, .double, .gradient, .corner: return true
        default: return false
        }
    }

    /// 专属框只兼容自己的形状。
    var supportedShapes: Set<AvatarShape> {
        switch self {
        case .circleRing: return [.circle]
        case .roundedFrame: return [.rounded]
        case .floral: return [.flower]
        case .heart: return [.heart]
        case .diamond: return [.diamond]
        default: return Set(AvatarShape.allCases)
        }
    }

    func supports(_ shape: AvatarShape) -> Bool { supportedShapes.contains(shape) }

    /// 当前形状下可选的框：通用 + 该形状专属。
    static func available(for shape: AvatarShape) -> [AvatarFrame] {
        allCases.filter { $0.supports(shape) }
    }

    /// 读持久化值：旧版本的星星框 / 六边框等已删除，按形状回退。
    static func sanitized(_ raw: String?, shape: AvatarShape) -> AvatarFrame {
        guard let raw, let value = AvatarFrame(rawValue: raw) else { return .solid }
        if value.supports(shape) { return value }
        return shape == .circle ? .solid : .none
    }

    /// 小尺寸头像上只保留最简样式。
    func simplified(for size: CGFloat) -> AvatarFrame {
        guard size < 40 else { return self }
        switch self {
        case .double, .corner, .gradient: return .solid
        default: return self
        }
    }
}

enum AvatarFrameKind { case code, resource }

/// 画在头像上方的框：描边贴合形状，装饰向外留一点空间。
struct AvatarFrameLayer: View {
    let frame: AvatarFrame
    let shape: AvatarShape
    let size: CGFloat

    private var effective: AvatarFrame { frame.simplified(for: size) }
    private var line: CGFloat { max(size * 0.018, 1) }

    var body: some View {
        Group {
            switch effective {
            case .none:
                EmptyView()
            case .solid:
                AvatarMaskShape(kind: shape)
                    .stroke(STVTheme.glassBorderLine, lineWidth: line)
            case .dashed:
                AvatarMaskShape(kind: shape)
                    .stroke(STVTheme.accentLine,
                            style: StrokeStyle(lineWidth: line, dash: [size * 0.08, size * 0.05]))
            case .double:
                ZStack {
                    AvatarMaskShape(kind: shape).stroke(STVTheme.glassBorderLine, lineWidth: line)
                    AvatarMaskShape(kind: shape).stroke(STVTheme.accentLine, lineWidth: line)
                        .padding(size * 0.07)
                }
            case .gradient:
                AvatarMaskShape(kind: shape)
                    .stroke(AngularGradient(colors: [STVTheme.accentPrimary, STVTheme.gold,
                                                     STVTheme.diamond, STVTheme.accentPrimary],
                                            center: .center),
                            lineWidth: line * 1.7)
            case .corner:
                ZStack {
                    AvatarMaskShape(kind: shape).stroke(STVTheme.glassBorderLine, lineWidth: line)
                    // 右下角小角标
                    Circle()
                        .fill(STVTheme.accentPrimary)
                        .frame(width: size * 0.16, height: size * 0.16)
                        .overlay(Image(systemName: "checkmark")
                            .font(.system(size: size * 0.08, weight: .bold))
                            .foregroundStyle(STVTheme.accentOnPrimary))
                        .offset(x: size * 0.34, y: size * 0.34)
                }
            case .circleRing, .roundedFrame, .floral, .heart, .diamond:
                // 专属框：贴着当前形状再向外画一圈强调线，不会和别的形状交叉。
                ZStack {
                    AvatarMaskShape(kind: shape).stroke(STVTheme.glassBorderLine, lineWidth: line)
                    AvatarMaskShape(kind: shape)
                        .stroke(STVTheme.accentLine, lineWidth: line)
                        .padding(-size * 0.06)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 通用头像视图

struct AvatarView: View {
    @ObservedObject private var store = LocalProfileStore.shared
    var image: UIImage? = nil
    var nickname: String = ""
    var size: CGFloat = 64
    var shapeOverride: AvatarShape? = nil
    var frameOverride: AvatarFrame? = nil
    var ring: Bool = true

    private var kind: AvatarShape { shapeOverride ?? store.avatarShape }
    private var frame: AvatarFrame { frameOverride ?? store.avatarFrame }
    private var source: UIImage? { image ?? store.avatar }
    private var name: String { nickname.isEmpty ? store.nickname : nickname }

    var body: some View {
        Group {
            if let source {
                Image(uiImage: source).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [STVTheme.accentPrimary.opacity(0.85), STVTheme.accentPrimary.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Text(String(name.prefix(1)))
                        .font(.stv(size * 0.4, weight: .heavy))
                        .foregroundStyle(STVTheme.accentOnPrimary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(AvatarMaskShape(kind: kind), style: FillStyle(eoFill: false))
        .overlay {
            if ring { AvatarFrameLayer(frame: frame == .none && ring ? .solid : frame, shape: kind, size: size) }
        }
        .shadow(color: STVTheme.shadowSoft, radius: 6, y: 2)
    }
}

// MARK: - 裁剪

/// 1:1 正方形裁剪画布：
/// - 画布底色用语义背景，不再写死黑色；
/// - 图片始终按完整外接正方形覆盖，最小缩放保证宽高都 >= 画布；
/// - 拖拽偏移按 `(scaledSize - canvasSize) / 2` 钳制，缩放变化后重新钳制；
/// - 导出只输出形状内部像素（透明 PNG），不会把底色带出去。
struct AvatarCropView: View {
    let source: UIImage
    let side: CGFloat
    let shape: AvatarShape
    @Binding var scale: CGFloat
    @Binding var offset: CGSize

    static let minScale: CGFloat = 1
    static let maxScale: CGFloat = 4

    @State private var startScale: CGFloat = 1
    @State private var startOffset: CGSize = .zero

    var body: some View {
        ZStack {
            // 画布底色：语义底色，不是死黑。
            STVTheme.bgElevated
            Image(uiImage: source)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .scaleEffect(clampedScale)
                .offset(clampOffset(offset))
                .mask(AvatarMaskShape(kind: shape).fill(style: FillStyle(eoFill: false)))
        }
        .frame(width: side, height: side)
        .background(STVTheme.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(AvatarMaskShape(kind: shape).stroke(STVTheme.accentLine, lineWidth: 1.2))
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { v in
                    offset = clampOffset(CGSize(width: startOffset.width + v.translation.width,
                                                height: startOffset.height + v.translation.height))
                }
                .onEnded { _ in
                    offset = clampOffset(offset)
                    startOffset = offset
                }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { v in
                    scale = min(max(startScale * v, Self.minScale), Self.maxScale)
                    offset = clampOffset(offset)
                }
                .onEnded { _ in
                    scale = min(max(scale, Self.minScale), Self.maxScale)
                    offset = clampOffset(offset)
                    startScale = scale
                    startOffset = offset
                }
        )
        .onAppear {
            scale = clampedScale
            offset = clampOffset(offset)
            startScale = scale
            startOffset = offset
        }
    }

    private var clampedScale: CGFloat {
        min(max(scale, Self.minScale), Self.maxScale)
    }

    /// 按「完整外接正方形」算最大可用偏移，菱形/爱心/花朵的尖角不会露出底色。
    private var maxOffset: CGSize {
        let scaled = side * clampedScale
        let maxValue = max(0, (scaled - side) / 2)
        return CGSize(width: maxValue, height: maxValue)
    }

    private func clampOffset(_ value: CGSize) -> CGSize {
        CGSize(width: min(max(value.width, -maxOffset.width), maxOffset.width),
               height: min(max(value.height, -maxOffset.height), maxOffset.height))
    }

    /// 导出：只输出形状内部像素，透明背景（PNG），并保持预览的缩放/偏移。
    @MainActor
    func rendered(pixel: CGFloat = 768) -> UIImage? {
        let ratio = pixel / max(side, 1)
        let content = Image(uiImage: source)
            .resizable()
            .scaledToFill()
            .frame(width: pixel, height: pixel)
            .scaleEffect(clampedScale)
            .offset(x: clampOffset(offset).width * ratio, y: clampOffset(offset).height * ratio)
            .frame(width: pixel, height: pixel)
            .mask(AvatarMaskShape(kind: shape).fill(style: FillStyle(eoFill: false)))

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        renderer.isOpaque = false
        return renderer.uiImage
    }

    @MainActor
    func renderedPNG(pixel: CGFloat = 768) -> Data? {
        rendered(pixel: pixel)?.pngData()
    }
}

// MARK: - 头像编辑面板

struct AvatarEditorSheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @ObservedObject private var theme = AppThemeStore.shared
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutMetrics) private var layout

    @State private var pickerItem: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var shape: AvatarShape = .circle
    @State private var frame: AvatarFrame = .none
    @State private var toast: String?
    @State private var didLoad = false

    private var side: CGFloat { min(max(layout.width - 96, 200), 320) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    cropSection
                    shapeSection
                    frameSection
                    resetSection
                }
                .padding(16)
            }
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("头像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { commit() }.fontWeight(.semibold)
                }
            }
        }
        .onAppear(perform: loadExisting)
        .onChange(of: shape) { newShape in
            if !frame.supports(newShape) {
                frame = newShape == .circle ? .solid : .none
            }
        }
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                if let data, let image = UIImage(data: data)?.normalizedUp() {
                    await MainActor.run {
                        source = image
                        // 换图重置位置与缩放，保留形状和框（不兼容按规则回退）。
                        scale = 1
                        offset = .zero
                        if !frame.supports(shape) {
                            frame = shape == .circle ? .solid : .none
                        }
                        pickerItem = nil
                        toast = "已更换图片，可继续调整"
                    }
                } else {
                    await MainActor.run { pickerItem = nil }
                }
            }
        }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
        .stvSheetColorScheme(theme.appearance.colorScheme ?? systemScheme)
    }

    // MARK: 打开时基于当前头像继续编辑

    private func loadExisting() {
        guard !didLoad else { return }
        didLoad = true
        shape = store.avatarShape
        frame = store.avatarFrame.supports(shape) ? store.avatarFrame : (shape == .circle ? .solid : .none)
        // 优先用源图 + 上次的缩放/偏移继续编辑；老数据只有裁剪结果时就用它。
        source = store.avatarSource ?? store.avatar
        scale = min(max(store.avatarScale, AvatarCropView.minScale), AvatarCropView.maxScale)
        offset = store.avatarOffset
    }

    // MARK: 裁剪

    @ViewBuilder
    private var cropSection: some View {
        VStack(spacing: 12) {
            if let source {
                AvatarCropView(source: source, side: side, shape: shape, scale: $scale, offset: $offset)
                HStack(spacing: 10) {
                    Text("缩放").font(.stv(12)).foregroundStyle(STVTheme.textSecondary)
                    Slider(value: $scale, in: AvatarCropView.minScale...AvatarCropView.maxScale)
                        .tint(STVTheme.accentPrimary)
                    Button {
                        DS.tick()
                        scale = AvatarCropView.minScale
                        offset = .zero
                    } label: {
                        Text("重置").font(.stv(12, weight: .semibold)).foregroundStyle(STVTheme.accentPrimary)
                    }
                    .buttonStyle(.plain)
                }
                pickerButton(title: "更换图片 / 更换头像")
            } else {
                ZStack {
                    AvatarMaskShape(kind: shape)
                        .fill(STVTheme.bgElevated)
                        .frame(width: side, height: side)
                    VStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(STVTheme.textTertiary)
                        Text("还没有头像")
                            .font(.stv(13, weight: .medium))
                            .foregroundStyle(STVTheme.textTertiary)
                    }
                }
                pickerButton(title: "从相册选择头像")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func pickerButton(title: String) -> some View {
        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
            Text(title)
                .font(.stv(15, weight: .semibold))
                .foregroundStyle(STVTheme.accentOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(STVTheme.accentPrimary, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: 形状

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("头像形状（5 种）").font(.stv(13, weight: .semibold)).foregroundStyle(STVTheme.textSecondary)
            HStack(spacing: 8) {
                ForEach(AvatarShape.allCases) { item in
                    Button {
                        DS.tick()
                        withAnimation(DS.motion(DS.select, reduce: false)) { shape = item }
                    } label: {
                        VStack(spacing: 5) {
                            AvatarView(size: 46, shapeOverride: item, frameOverride: .none, ring: false)
                                .frame(height: 52)
                                .overlay {
                                    if shape == item {
                                        AvatarMaskShape(kind: item)
                                            .stroke(STVTheme.accentPrimary, lineWidth: 2)
                                    }
                                }
                            Text(item.title)
                                .font(.stv(9.5, weight: shape == item ? .semibold : .regular))
                                .foregroundStyle(shape == item ? STVTheme.accentPrimary : STVTheme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                }
            }
        }
        .padding(12)
        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
    }

    // MARK: 头像框（按形状筛选）

    private var frameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("头像框").font(.stv(13, weight: .semibold)).foregroundStyle(STVTheme.textSecondary)
                Spacer(minLength: 0)
                Text("仅显示 \(shape.title) 可用")
                    .font(.stv(10))
                    .foregroundStyle(STVTheme.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AvatarFrame.available(for: shape)) { item in
                        Button {
                            DS.tick()
                            withAnimation(DS.motion(DS.select, reduce: false)) { frame = item }
                        } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    AvatarView(size: 40, shapeOverride: shape, frameOverride: .none, ring: false)
                                    AvatarFrameLayer(frame: item, shape: shape, size: 40)
                                        .frame(width: 40, height: 40)
                                }
                                .frame(width: 48, height: 48)
                                Text(item.title)
                                    .font(.stv(9, weight: frame == item ? .semibold : .regular))
                                    .foregroundStyle(frame == item ? STVTheme.accentPrimary : STVTheme.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(12)
        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
    }

    // MARK: 恢复

    private var resetSection: some View {
        VStack(spacing: 8) {
            if source != nil {
                Button {
                    DS.tick()
                    store.resetAvatarImage()
                    source = nil
                    scale = AvatarCropView.minScale
                    offset = .zero
                    toast = "已恢复默认头像"
                } label: {
                    Text("恢复默认头像")
                        .font(.stv(14, weight: .medium))
                        .foregroundStyle(STVTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(STVTheme.glassBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Button {
                DS.tick()
                withAnimation(DS.motion(DS.select, reduce: false)) {
                    shape = .circle
                    frame = .solid
                }
                toast = "已恢复默认形状与头像框"
            } label: {
                Text("恢复默认形状 / 头像框")
                    .font(.stv(14, weight: .medium))
                    .foregroundStyle(STVTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(STVTheme.glassBackground, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 保存

    private func commit() {
        guard let source else {
            store.avatarShape = shape
            store.avatarFrame = frame
            dismiss()
            return
        }
        let crop = AvatarCropView(source: source, side: side, shape: shape, scale: $scale, offset: $offset)
        let png = crop.renderedPNG()
        store.commitAvatar(source: source, croppedPNG: png, scale: scale, offset: offset, shape: shape, frame: frame)
        toast = "头像已更新"
        dismiss()
    }
}

extension UIImage {
    func normalizedUp() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
