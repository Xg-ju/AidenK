import SwiftUI

/// 导航栏新的「发现」页：只放接入的平台（第一版：抖音、人人视频）。
/// 平台是一条数据（`DiscoverPlatform`），以后加平台不用改版式。
struct PlatformDiscoverView: View {
    @StateObject private var status = DiscoverStatusStore()
    @State private var query = ""
    @Environment(\.layoutMetrics) private var layout

    private var platforms: [DiscoverPlatform] {
        let all = DiscoverPlatform.all
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return all }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(keyword) || $0.subtitle.localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                searchField
                VStack(spacing: 10) {
                    ForEach(platforms) { platform in
                        NavigationLink {
                            PlatformHomeView(platform: platform)
                        } label: {
                            DiscoverPlatformRow(platform: platform, state: status.state(platform.mode))
                        }
                        .buttonStyle(.plain)
                    }
                    if platforms.isEmpty {
                        DSEmptyState("没有匹配的平台", systemImage: "magnifyingglass", message: "换个关键词试试，或等我们接更多平台。")
                            .padding(.top, 60)
                    }
                }
                Text("更多平台（B站、小红书、网盘片源）陆续接入，入口不会变。")
                    .font(.footnote)
                    .foregroundStyle(STVTheme.tertiary)
                    .padding(.top, 6)
            }
            .padding(.horizontal, layout.useRail ? 28 : 16)
            .padding(.top, 8)
            .padding(.bottom, 120)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(STVTheme.bg.ignoresSafeArea())
        .task { await status.refresh() }
        .refreshable { await status.refresh() }
        .accessibilityIdentifier("screen.discover")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("发现")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(STVTheme.text)
            Text("接入的平台都在这里，点进去就是平台自己的内容。")
                .font(.subheadline)
                .foregroundStyle(STVTheme.secondary)
        }
        .padding(.top, 6)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(STVTheme.tertiary)
            TextField("搜索平台", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.subheadline)
                .foregroundStyle(STVTheme.text)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(STVTheme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(STVTheme.glass, in: Capsule())
        .overlay(Capsule().stroke(STVTheme.glassBorder, lineWidth: 0.7))
    }
}

private struct DiscoverPlatformRow: View {
    let platform: DiscoverPlatform
    let state: DiscoverStatusStore.State

    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [platform.tint.opacity(0.95), platform.tint.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 50, height: 50)
                .overlay {
                    Image(systemName: platform.symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(platform.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(STVTheme.text)
                Text(platform.subtitle)
                    .font(.footnote)
                    .foregroundStyle(STVTheme.secondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(state.color).frame(width: 6, height: 6)
                    Text(state.text)
                        .font(.caption2)
                        .foregroundStyle(STVTheme.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(STVTheme.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(STVTheme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(STVTheme.cardBorder, lineWidth: 0.7)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
