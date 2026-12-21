import SwiftUI

/// 导航栏「发现」页：一个「切换平台」按钮 + 当前平台的内容。
/// 平台是一条数据（`DiscoverPlatform`），换平台只换 `current`，页面本身不跳转，
/// 所以从作品进详情再返回时，导航状态始终是干净的。
struct PlatformDiscoverView: View {
    @StateObject private var status = DiscoverStatusStore()
    @State private var current: String = DiscoverPlatform.all.first?.id ?? "douyin"
    @Environment(\.layoutMetrics) private var layout

    private var platform: DiscoverPlatform {
        DiscoverPlatform.find(current) ?? DiscoverPlatform.all[0]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            PlatformHomeView(platform: platform)
                .id(platform.id)
        }
        .background(STVTheme.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await status.refresh() }
        .accessibilityIdentifier("screen.discover")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("发现")
                    .dsFont(28, .bold, relativeTo: .title)
                    .foregroundStyle(STVTheme.text)
                Text(platform.subtitle)
                    .dsFont(12, relativeTo: .caption)
                    .foregroundStyle(STVTheme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            switcher
        }
        .padding(.horizontal, layout.useRail ? 28 : 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    /// 「切换平台」按钮：点开就是平台列表，选中即刻换成该平台的内容。
    private var switcher: some View {
        Menu {
            ForEach(DiscoverPlatform.all) { item in
                Button {
                    guard item.id != current else { return }
                    DS.tick()
                    current = item.id
                } label: {
                    if item.id == current {
                        Label(item.name, systemImage: "checkmark")
                    } else {
                        Label(item.name, systemImage: item.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: platform.symbol)
                    .font(.system(size: 13, weight: .semibold))
                Text("切换平台")
                    .dsFont(14, .semibold, relativeTo: .subheadline)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(STVTheme.onAccent)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(STVTheme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("discover.switchPlatform")
    }
}
