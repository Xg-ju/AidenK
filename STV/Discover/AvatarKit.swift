import SwiftUI
import PhotosUI
import UIKit

// MARK: - 头像形状（11 种，均为单一闭合 Path）

enum AvatarShape: String, CaseIterable, Identifiable {
    case circle, rounded, square, oval, flower, heart, star, hexagon, octagon, diamond, bubble

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return "圆形"
        case .rounded: return "圆角方形"
        case .square: return "方形"
        case .oval: return "椭圆形"
        case .flower: return "花朵形"
        case .heart: return "爱心形"
        case .star: return "星星形"
        case .hexagon: return "六边形"
        case .octagon: return "八边形"
        case .diamond: return "菱形"
        case .bubble: return "气泡形"
        }
    }

    var symbol: String {
        switch self {
        case .circle: return "circle"
        case .rounded: return "app"
        case .square: return "square"
        case .oval: return "oval"
        case .flower: return "camera.macro"
        case .heart: return "heart"
        case .star: return "star"
        case .hexagon: return "hexagon"
        case .octagon: return "octagon"
        case .diamond: return "diamond"
        case .bubble: return "bubble.left"
        }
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

        case .square:
            p.addRect(rect)

        case .oval:
            p.addEllipse(in: rect.insetBy(dx: w * 0.04, dy: h * 0.13))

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

        case .star:
            let outer = min(w, h) * 0.5
            let inner = outer * 0.47
            for i in 0..<10 {
                let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                let r = i % 2 == 0 ? outer : inner
                let pt = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()

        case .hexagon:
            polygon(&p, center: CGPoint(x: cx, y: cy), radius: min(w, h) * 0.5, sides: 6, rotation: -.pi / 2)

        case .octagon:
            polygon(&p, center: CGPoint(x: cx, y: cy), radius: min(w, h) * 0.5, sides: 8, rotation: -.pi / 8)

        case .diamond:
            p.move(to: CGPoint(x: cx, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: cy))
            p.addLine(to: CGPoint(x: cx, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: cy))
            p.closeSubpath()

        case .bubble:
            // 尾巴和主体是一条闭合路径：绕到左下角时拐出去再回来。
            let r = min(w, h) * 0.26
            p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r),
                           control: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.66 - r))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.minY + h * 0.66),
                           control: CGPoint(x: rect.maxX, y: rect.minY + h * 0.66))
            p.addLine(to: CGPoint(x: rect.minX + w * 0.46, y: rect.minY + h * 0.66))
            p.addLine(to: CGPoint(x: rect.minX + w * 0.20, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + w * 0.24, y: rect.minY + h * 0.66))
            p.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY + h * 0.66))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + h * 0.66 - r),
                           control: CGPoint(x: rect.minX, y: rect.minY + h * 0.66))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
            p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY),
                           control: CGPoint(x: rect.minX, y: rect.minY))
            p.closeSubpath()
        }

        return p
    }

    private func polygon(_ p: inout Path, center: CGPoint, radius: CGFloat, sides: Int, rotation: CGFloat) {
        for i in 0..<sides {
            let angle = rotation + CGFloat(i) * 2 * .pi / CGFloat(sides)
            let pt = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
    }
}

// MARK: - 头像框

/// 头像框：轻量代码框为主，`resource` 留给后续插画框 / 动态框。
enum AvatarFrame: String, CaseIterable, Identifiable {
    case none, solid, dashed, double, gradient, corner
    case floral, heart, star, hexagon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无边框"
        case .solid: return "实线"
        case .dashed: return "虚线"
        case .double: return "双层"
        case .gradient: return "渐变"
        case .corner: return "角标"
        case .floral: return "花朵框"
        case .heart: return "爱心框"
        case .star: return "星空框"
        case .hexagon: return "六边框"
        }
    }

    var kind: AvatarFrameKind { self == .none ? .code : .code }

    /// 预留：插画框资源名（PNG/PDF），当前全部走代码。
    var resource: String? { nil }

    /// 小尺寸头像上只保留最简样式。
    func simplified(for size: CGFloat) -> AvatarFrame {
        guard size < 40 else { return self }
        switch self {
        case .double, .corner, .gradient: return .solid
        case .floral, .heart, .star, .hexagon: return .solid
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
            case .floral, .heart, .star, .hexagon:
                let decorative: AvatarShape = effective == .floral ? .flower
                    : effective == .heart ? .heart
                    : effective == .star ? .star : .hexagon
                ZStack {
                    AvatarMaskShape(kind: shape).stroke(STVTheme.glassBorderLine, lineWidth: line)
                    AvatarMaskShape(kind: decorative)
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
                        .font(.system(size: size * 0.4, weight: .heavy))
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

struct AvatarCropView: View {
    let source: UIImage
    let side: CGFloat
    let shape: AvatarShape
    @Binding var scale: CGFloat
    @Binding var offset: CGSize

    @State private var startScale: CGFloat = 1
    @State private var startOffset: CGSize = .zero

    private let minScale: CGFloat = 1
    private let maxScale: CGFloat = 4

    var body: some View {
        ZStack {
            // 蒙版外压暗，蒙版内保留原亮度
            Color.black.opacity(0.86)
            Image(uiImage: source)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .scaleEffect(scale)
                .offset(offset)
                .mask(AvatarMaskShape(kind: shape).fill(style: FillStyle(eoFill: false)))
        }
        .frame(width: side, height: side)
        .overlay(AvatarMaskShape(kind: shape).stroke(STVTheme.accentLine, lineWidth: 1.2))
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { v in
                    offset = CGSize(width: startOffset.width + v.translation.width,
                                    height: startOffset.height + v.translation.height)
                }
                .onEnded { _ in startOffset = offset }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { v in scale = min(max(startScale * v, minScale), maxScale) }
                .onEnded { _ in startScale = scale }
        )
        .onAppear {
            startScale = scale
            startOffset = offset
        }
    }

    @MainActor
    func rendered(pixel side: CGFloat = 768) -> UIImage? {
        let ratio = side / max(self.side, 1)
        let content = ZStack {
            Color.black
            Image(uiImage: source)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .scaleEffect(scale)
                .offset(x: offset.width * ratio, y: offset.height * ratio)
        }
        .frame(width: side, height: side)
        .clipped()

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

// MARK: - 头像编辑面板

struct AvatarEditorSheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutMetrics) private var layout

    @State private var pickerItem: PhotosPickerItem?
    @State private var working: UIImage?
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var shape: AvatarShape = .circle
    @State private var frame: AvatarFrame = .none
    @State private var toast: String?

    private var side: CGFloat { min(max(layout.width - 96, 200), 300) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let working {
                        cropSection(working)
                    } else {
                        currentSection
                    }
                    shapeSection
                    frameSection
                }
                .padding(16)
            }
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("头像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if working != nil {
                        Button("完成") { commitCrop() }.fontWeight(.semibold)
                    } else {
                        Button("完成") {
                            store.avatarShape = shape
                            store.avatarFrame = frame
                            dismiss()
                        }
                    }
                }
            }
        }
        .onAppear {
            shape = store.avatarShape
            frame = store.avatarFrame
        }
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                if let data, let image = UIImage(data: data)?.normalizedUp() {
                    await MainActor.run {
                        working = image
                        // 换图重置位置与缩放，但保留形状/头像框
                        scale = 1
                        offset = .zero
                        pickerItem = nil
                    }
                } else {
                    await MainActor.run { pickerItem = nil }
                }
            }
        }
        .dsToast($toast, icon: "checkmark.circle.fill", bottom: 12)
    }

    private var currentSection: some View {
        VStack(spacing: 14) {
            ZStack {
                AvatarView(size: 108, shapeOverride: shape, frameOverride: frame, ring: false)
                AvatarFrameLayer(frame: frame, shape: shape, size: 108)
                    .frame(width: 108, height: 108)
            }
            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                Text(store.avatar == nil ? "从相册选择头像" : "更换图片 / 更换头像")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(STVTheme.accentOnPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(STVTheme.accentPrimary, in: Capsule())
            }
            .buttonStyle(.plain)

            if store.avatar != nil {
                Button(role: .destructive) {
                    store.removeAvatar()
                    toast = "已恢复默认头像"
                } label: {
                    Text("恢复默认头像")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(STVTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(STVTheme.glassBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func cropSection(_ image: UIImage) -> some View {
        VStack(spacing: 12) {
            AvatarCropView(source: image, side: side, shape: shape, scale: $scale, offset: $offset)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 10) {
                Text("缩放").font(.system(size: 12)).foregroundStyle(STVTheme.textSecondary)
                Slider(value: $scale, in: 1...4).tint(STVTheme.accentPrimary)
                Button {
                    DS.tick()
                    scale = 1
                    offset = .zero
                } label: {
                    Text("重置").font(.system(size: 12, weight: .semibold)).foregroundStyle(STVTheme.accentPrimary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("头像形状").font(.system(size: 13, weight: .semibold)).foregroundStyle(STVTheme.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AvatarShape.allCases) { item in
                        Button {
                            DS.tick()
                            withAnimation(DS.motion(DS.select, reduce: false)) { shape = item }
                        } label: {
                            VStack(spacing: 5) {
                                AvatarView(size: 44, shapeOverride: item, frameOverride: .none, ring: false)
                                    .overlay {
                                        if shape == item {
                                            AvatarMaskShape(kind: item)
                                                .stroke(STVTheme.accentPrimary, lineWidth: 2)
                                        }
                                    }
                                Text(item.title)
                                    .font(.system(size: 9, weight: shape == item ? .semibold : .regular))
                                    .foregroundStyle(shape == item ? STVTheme.accentPrimary : STVTheme.textTertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(12)
        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
    }

    private var frameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("头像框").font(.system(size: 13, weight: .semibold)).foregroundStyle(STVTheme.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AvatarFrame.allCases) { item in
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
                                .frame(width: 46, height: 46)
                                Text(item.title)
                                    .font(.system(size: 9, weight: frame == item ? .semibold : .regular))
                                    .foregroundStyle(frame == item ? STVTheme.accentPrimary : STVTheme.textTertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(12)
        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
    }

    private func commitCrop() {
        guard let working else { return }
        let crop = AvatarCropView(source: working, side: side, shape: shape, scale: $scale, offset: $offset)
        let image = crop.rendered() ?? working
        store.avatarShape = shape
        store.avatarFrame = frame
        store.setAvatar(image)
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
