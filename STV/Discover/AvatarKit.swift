import SwiftUI
import PhotosUI
import UIKit

// MARK: - 头像形状

/// 头像显示形状。所有头像位置共用同一份配置（`LocalProfileStore.avatarShape`）。
enum AvatarShape: String, CaseIterable, Identifiable {
    case circle, rounded, square, cloud, bubble, hexagon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return "圆形"
        case .rounded: return "圆角方形"
        case .square: return "正方形"
        case .cloud: return "云朵"
        case .bubble: return "气泡"
        case .hexagon: return "六边形"
        }
    }

    var symbol: String {
        switch self {
        case .circle: return "circle"
        case .rounded: return "app"
        case .square: return "square"
        case .cloud: return "cloud"
        case .bubble: return "bubble.left"
        case .hexagon: return "hexagon"
        }
    }
}

/// 真正的裁剪蒙版：每种形状都用 `Path` 画出来，`.clipShape` 直接切图，不是叠一张遮罩图。
struct AvatarMaskShape: Shape {
    var kind: AvatarShape

    func path(in rect: CGRect) -> Path {
        switch kind {
        case .circle:
            return Path(ellipseIn: rect)

        case .rounded:
            let r = min(rect.width, rect.height) * 0.28
            return Path(roundedRect: rect, cornerRadius: r, style: .continuous)

        case .square:
            return Path(rect)

        case .hexagon:
            let w = rect.width, h = rect.height
            let cx = rect.midX, cy = rect.midY
            let pts = [
                CGPoint(x: cx, y: rect.minY),
                CGPoint(x: rect.maxX, y: cy - h * 0.25),
                CGPoint(x: rect.maxX, y: cy + h * 0.25),
                CGPoint(x: cx, y: rect.maxY),
                CGPoint(x: rect.minX, y: cy + h * 0.25),
                CGPoint(x: rect.minX, y: cy - h * 0.25)
            ]
            _ = w
            var p = Path()
            p.move(to: pts[0])
            for pt in pts.dropFirst() { p.addLine(to: pt) }
            p.closeSubpath()
            return p

        case .cloud:
            // 三团云 + 底部圆角块，重叠部分按 nonzero 填充自动并成一片。
            var p = Path()
            let w = rect.width, h = rect.height
            p.addEllipse(in: CGRect(x: rect.minX + w * 0.04, y: rect.minY + h * 0.36, width: w * 0.46, height: h * 0.46))
            p.addEllipse(in: CGRect(x: rect.minX + w * 0.26, y: rect.minY + h * 0.16, width: w * 0.42, height: h * 0.46))
            p.addEllipse(in: CGRect(x: rect.minX + w * 0.50, y: rect.minY + h * 0.34, width: w * 0.46, height: h * 0.46))
            p.addRoundedRect(in: CGRect(x: rect.minX + w * 0.10, y: rect.minY + h * 0.50,
                                        width: w * 0.80, height: h * 0.32),
                             cornerSize: CGSize(width: w * 0.16, height: h * 0.16))
            return p

        case .bubble:
            let w = rect.width, h = rect.height
            var p = Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: w, height: h * 0.78),
                         cornerRadius: min(w, h) * 0.30, style: .continuous)
            var tail = Path()
            tail.move(to: CGPoint(x: rect.minX + w * 0.22, y: rect.minY + h * 0.70))
            tail.addLine(to: CGPoint(x: rect.minX + w * 0.16, y: rect.maxY))
            tail.addLine(to: CGPoint(x: rect.minX + w * 0.46, y: rect.minY + h * 0.74))
            tail.closeSubpath()
            p.addPath(tail)
            return p
        }
    }
}

// MARK: - 通用头像视图

/// 所有头像位置都渲染这一个视图，形状 / 描边 / 阴影统一。
struct AvatarView: View {
    @ObservedObject private var store = LocalProfileStore.shared
    var image: UIImage? = nil
    var nickname: String = ""
    var size: CGFloat = 64
    /// 传了就覆盖全局形状（用于形状预览），不传就跟随设置。
    var shapeOverride: AvatarShape? = nil
    var ring: Bool = true

    private var kind: AvatarShape { shapeOverride ?? store.avatarShape }
    private var source: UIImage? { image ?? store.avatar }
    private var name: String { nickname.isEmpty ? store.nickname : nickname }

    var body: some View {
        Group {
            if let source {
                Image(uiImage: source)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [STVTheme.accentPrimary.opacity(0.85), STVTheme.accentPrimary.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(
                        Text(String(name.prefix(1)))
                            .font(.stv(size * 0.4, weight: .heavy))
                            .foregroundStyle(STVTheme.accentOnPrimary)
                    )
            }
        }
        .frame(width: size, height: size)
        .clipShape(AvatarMaskShape(kind: kind), style: FillStyle(eoFill: false))
        .overlay {
            if ring {
                AvatarMaskShape(kind: kind)
                    .stroke(STVTheme.glassBorderLine, lineWidth: 0.9)
            }
        }
        .shadow(color: STVTheme.shadowSoft, radius: 6, y: 2)
    }
}

// MARK: - 裁剪

/// 裁剪面板：拖动移动、双指缩放，框内所见即最终头像。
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
            Color.black.opacity(0.9)
            Image(uiImage: source)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .scaleEffect(scale)
                .offset(offset)
        }
        .frame(width: side, height: side)
        .clipShape(AvatarMaskShape(kind: shape), style: FillStyle(eoFill: false))
        .overlay(AvatarMaskShape(kind: shape).stroke(STVTheme.accentLine, lineWidth: 1.4))
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    offset = CGSize(width: startOffset.width + value.translation.width,
                                    height: startOffset.height + value.translation.height)
                }
                .onEnded { _ in startOffset = offset }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    scale = min(max(startScale * value, minScale), maxScale)
                }
                .onEnded { _ in startScale = scale }
        )
        .onAppear {
            startScale = scale
            startOffset = offset
        }
    }

    /// 按当前缩放 / 位移把裁剪结果画成正方形图片（256pt @3x ≈ 768px）。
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

/// 「我的」→ 点头像：换图 → 拖动/缩放裁剪 → 落盘，顺带管形状。
struct AvatarEditorSheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutMetrics) private var layout

    @State private var pickerItem: PhotosPickerItem?
    @State private var working: UIImage?
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var shape: AvatarShape = .circle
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
                    if working != nil {
                        hint
                    }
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
                    if working != nil {
                        Button("完成") { commitCrop() }
                            .fontWeight(.semibold)
                    } else {
                        Button("完成") {
                            store.avatarShape = shape
                            dismiss()
                        }
                    }
                }
            }
        }
        .onAppear { shape = store.avatarShape }
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                if let data, let image = UIImage(data: data)?.normalizedUp() {
                    await MainActor.run {
                        working = image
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

    // MARK: Pieces

    private var currentSection: some View {
        VStack(spacing: 14) {
            AvatarView(size: 108, shapeOverride: shape)
            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                Text(store.avatar == nil ? "从相册选择头像" : "更换头像")
                    .font(.stv(15, weight: .semibold))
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
                        .font(.stv(14, weight: .medium))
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
                Text("缩放").font(.stv(12)).foregroundStyle(STVTheme.textSecondary)
                Slider(value: $scale, in: 1...4)
                    .tint(STVTheme.accentPrimary)
                Button {
                    DS.tick()
                    scale = 1
                    offset = .zero
                } label: {
                    Text("重置")
                        .font(.stv(12, weight: .semibold))
                        .foregroundStyle(STVTheme.accentPrimary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("头像形状")
                .font(.stv(13, weight: .semibold))
                .foregroundStyle(STVTheme.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AvatarShape.allCases) { item in
                        Button {
                            DS.tick()
                            withAnimation(DS.motion(DS.select, reduce: false)) { shape = item }
                        } label: {
                            VStack(spacing: 6) {
                                AvatarView(size: 52, shapeOverride: item, ring: false)
                                    .overlay {
                                        if shape == item {
                                            AvatarMaskShape(kind: item)
                                                .stroke(STVTheme.accentPrimary, lineWidth: 2)
                                        }
                                    }
                                Text(item.title)
                                    .font(.stv(10, weight: shape == item ? .semibold : .regular))
                                    .foregroundStyle(shape == item ? STVTheme.accentPrimary : STVTheme.textTertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            Button {
                DS.tick()
                shape = .circle
            } label: {
                Text("恢复默认形状（圆形）")
                    .font(.stv(12, weight: .medium))
                    .foregroundStyle(STVTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(STVTheme.borderSubtle, lineWidth: 0.7))
    }

    private var hint: some View {
        Text("拖动移动、双指缩放；框内看到的就是裁出来的头像。")
            .font(.stv(11))
            .foregroundStyle(STVTheme.textTertiary)
    }

    // MARK: Actions

    private func commitCrop() {
        guard let working else { return }
        let crop = AvatarCropView(source: working, side: side, shape: shape, scale: $scale, offset: $offset)
        let image = crop.rendered() ?? working
        store.avatarShape = shape
        store.setAvatar(image)
        toast = "头像已更新"
        dismiss()
    }
}

extension UIImage {
    /// 相册图片可能带 EXIF 方向，先按方向画正，避免裁剪后头像躺着。
    func normalizedUp() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
