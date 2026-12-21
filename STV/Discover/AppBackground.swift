import SwiftUI
import UIKit
import PhotosUI

/// 自定义背景：从相册挑一张图，铺在整个 App 底下（模糊 + 压暗可调）。
/// 图片存在 Application Support/STVBackground.jpg，参数存 UserDefaults。
final class AppBackgroundStore: ObservableObject {
    static let shared = AppBackgroundStore()

    /// 供 `STVTheme.bg` 这种非隔离上下文同步判断，避免每帧读单例状态。
    nonisolated(unsafe) static var isActive = false

    static let enabledKey = "stv.bg.enabled"
    static let blurKey = "stv.bg.blur"
    static let dimKey = "stv.bg.dim"

    @Published private(set) var image: UIImage?
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            refreshActive()
            if enabled { AchievementCenter.shared.note("decor.background") }
        }
    }
    @Published var blur: Double {
        didSet { UserDefaults.standard.set(blur, forKey: Self.blurKey) }
    }
    @Published var dim: Double {
        didSet { UserDefaults.standard.set(dim, forKey: Self.dimKey) }
    }

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("STVBackground.jpg")
    }

    private init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: Self.enabledKey) as? Bool ?? false
        let savedBlur = d.object(forKey: Self.blurKey) as? Double ?? 0
        blur = min(max(savedBlur, 0), 30)
        let savedDim = d.object(forKey: Self.dimKey) as? Double ?? 0.18
        dim = min(max(savedDim, 0), 0.8)
        if let url = Self.fileURL, let data = try? Data(contentsOf: url) {
            image = UIImage(data: data)
        }
        refreshActive()
    }

    var hasImage: Bool { image != nil }

    func setImage(_ image: UIImage) {
        self.image = image
        if let url = Self.fileURL {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = image.jpegData(compressionQuality: 0.92) {
                try? data.write(to: url, options: .atomic)
            }
        }
        enabled = true
        refreshActive()
    }

    func removeImage() {
        image = nil
        if let url = Self.fileURL { try? FileManager.default.removeItem(at: url) }
        enabled = false
        refreshActive()
    }

    private func refreshActive() {
        Self.isActive = enabled && image != nil
    }
}

/// 铺在最底层的背景图，只有开启并有图时才画。
/// 层级顺序固定：图片 → 模糊 → 压暗（随浅/深色调整）→ 页面内容。
struct AppBackgroundLayer: View {
    @ObservedObject private var store = AppBackgroundStore.shared
    @Environment(\.colorScheme) private var scheme

    /// 浅色模式下压暗弱一点，避免整屏发灰；深色模式按原强度压，保证白字可读。
    private var scrim: Color {
        Color.black.opacity(store.dim * (scheme == .dark ? 1.0 : 0.8))
    }

    var body: some View {
        GeometryReader { geo in
            if store.enabled, let image = store.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .blur(radius: store.blur)
                    .overlay(scrim)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 设置 - 外观与背景 里的「自定义背景」面板。
struct AppBackgroundSettingsView: View {
    @ObservedObject private var store = AppBackgroundStore.shared
    @State private var pickerItem: PhotosPickerItem?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            preview

            Toggle(isOn: $store.enabled) {
                Text("启用自定义背景")
                    .font(.stv(15, weight: .medium))
                    .foregroundStyle(STVTheme.text)
            }
            .tint(STVTheme.accent)
            .disabled(!store.hasImage)

            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                Label(store.hasImage ? "更换图片" : "从相册选择图片", systemImage: "photo.on.rectangle.angled")
                    .font(.stv(15, weight: .medium))
                    .foregroundStyle(STVTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(STVTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy)

            slider("模糊", value: $store.blur, range: 0...30)
            slider("压暗", value: $store.dim, range: 0...0.8)

            if store.hasImage {
                Button(role: .destructive) {
                    store.removeImage()
                } label: {
                    Text("移除背景图")
                        .font(.stv(15, weight: .medium))
                        .foregroundStyle(STVTheme.accentWarm)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(STVTheme.glass, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(STVTheme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(STVTheme.cardBorder, lineWidth: 0.7))
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            busy = true
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                let image = data.flatMap { UIImage(data: $0) }
                await MainActor.run {
                    if let image { store.setImage(image) }
                    busy = false
                    pickerItem = nil
                }
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(STVTheme.surface)
            if let image = store.image, store.enabled {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 128)
                    .blur(radius: store.blur * 0.6)
                    .overlay(Color.black.opacity(store.dim))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.stv(22, weight: .regular))
                        .foregroundStyle(STVTheme.tertiary)
                    Text(store.hasImage ? "背景已关闭" : "还没有背景图")
                        .font(.stv(12))
                        .foregroundStyle(STVTheme.tertiary)
                }
            }
        }
        .frame(height: 128)
        .clipped()
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.stv(14)).foregroundStyle(STVTheme.secondary)
                Spacer()
                Text(String(format: "%.0f", value.wrappedValue.scaled(to: range)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(STVTheme.tertiary)
            }
            Slider(value: value, in: range)
                .tint(STVTheme.accent)
        }
    }
}

private extension Double {
    func scaled(to range: ClosedRange<Double>) -> Double {
        range.upperBound <= 1 ? self * 100 : self
    }
}
