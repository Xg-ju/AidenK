import SwiftUI

/// 单个平台的内容页：频道 chip + 网格 + 平台内搜索，列表项进现有详情页与播放器。
struct PlatformHomeView: View {
    let platform: DiscoverPlatform

    @State private var categories: [SiteCategory] = []
    @State private var selected: SiteCategory?
    @State private var keyword = ""
    @State private var searchTerm: String?
    @State private var items: [HGSeries] = []
    @State private var page = 0
    @State private var hasMore = false
    @State private var loading = false
    @State private var error: Error?
    @State private var didBootstrap = false
    @State private var signedIn = false
    @State private var showLogin = false

    private var provider: SiteProvider? { Sites.provider(platform.source) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    searchField
                    if platform.supportsCookieLogin && !signedIn && MyDouyinCoreBuiltin.isLinked {
                        Button {
                            showLogin = true
                        } label: {
                            Text("登录")
                                .dsFont(14, .semibold, relativeTo: .subheadline)
                                .foregroundStyle(STVTheme.accent)
                                .padding(.horizontal, 14)
                                .frame(height: 42)
                                .background(STVTheme.accentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
                .padding(.trailing, 16)
                chipBar
                content
            }
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(STVTheme.bg.ignoresSafeArea())
        .sheet(isPresented: $showLogin) {
            CoreLoginSheet(platform: platform)
                .onDisappear {
                    Task {
                        await refreshAuth()
                        reload()
                    }
                }
        }
        .task {
            guard !didBootstrap else { return }
            didBootstrap = true
            await bootstrap()
        }
        .refreshable { reload() }
        .accessibilityIdentifier("screen.platform")
    }

    // MARK: Header

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(STVTheme.tertiary)
            TextField("在\(platform.name)里搜", text: $keyword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.subheadline)
                .foregroundStyle(STVTheme.text)
                .submitLabel(.search)
                .onSubmit { runSearch() }
            if searchTerm != nil || !keyword.isEmpty {
                Button {
                    keyword = ""
                    searchTerm = nil
                    reload()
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
        .padding(.leading, 16)
    }

    private var chipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.id) { category in
                    let active = searchTerm == nil && (selected?.id ?? categories.first?.id) == category.id
                    Button {
                        selected = category
                        searchTerm = nil
                        reload()
                    } label: {
                        Text(category.title)
                            .font(.system(size: 14, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? STVTheme.onAccent : STVTheme.text)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(
                                active ? AnyShapeStyle(STVTheme.accent) : AnyShapeStyle(STVTheme.glass),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let error, items.isEmpty {
            ErrorStateView(error: error) { reload() }
                .padding(.top, 40)
        } else if items.isEmpty && loading {
            ProgressView()
                .tint(STVTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else if items.isEmpty {
            DSEmptyState(
                searchTerm == nil ? "这个频道还没有内容" : "没搜到相关结果",
                systemImage: "film.stack",
                message: "换一个频道或关键词；已登录的账号能拿到更多内容。"
            )
            .padding(.top, 40)
        } else {
            NumberedGrid(items: items, numbered: false, hasMore: hasMore, loading: loading) { loadMore() }
                .padding(.top, 4)
        }
    }

    // MARK: Loading

    private func bootstrap() async {
        if let provider {
            categories = provider.categories
            selected = categories.first
            if MyDouyinCoreBuiltin.isLinked, (try? await MyDouyinCoreRuntime.shared.info()) != nil,
               let channels = try? await CoreModeClient.shared.channels(platform.mode) {
                // 视频平台只留能铺成网格的频道；书和笔记平台把内核给的频道全留下（书架 / 榜单 / 分区）。
                let visible = platform.kind == .video
                    ? channels.filter { ["short_feed", "grid", "shelves"].contains($0.kind ?? "grid") }
                    : channels
                if !visible.isEmpty {
                    CoreChannelCache.shared.store(platform.mode, channels: visible)
                    categories = visible.map { SiteCategory(id: $0.id, title: $0.title, path: $0.id) }
                    selected = categories.first
                }
            }
        }
        await refreshAuth()
        reload()
    }

    private func refreshAuth() async {
        guard MyDouyinCoreBuiltin.isLinked,
              (try? await MyDouyinCoreRuntime.shared.info()) != nil,
              let state = try? await CoreModeClient.shared.authState(platform.mode),
              let value = state.signedIn else { return }
        signedIn = value
    }

    private func runSearch() {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searchTerm = term
        reload()
    }

    private func reload() {
        page = 0
        hasMore = true
        items = []
        error = nil
        loading = false
        fetch(next: 1)
    }

    private func loadMore() {
        guard hasMore, !loading else { return }
        fetch(next: page + 1)
    }

    private func fetch(next: Int) {
        guard let provider else {
            error = ProviderError.unsupported(platform.name)
            return
        }
        loading = true
        let category = selected ?? provider.categories.first ?? SiteCategory(id: "home", title: "精选", path: "home")
        let term = searchTerm
        Task {
            do {
                let result: HGPage
                if let term {
                    result = try await provider.search(term, page: next)
                } else {
                    result = try await provider.list(category, page: next)
                }
                await MainActor.run {
                    page = next
                    items = next == 1 ? result.items : items + result.items
                    hasMore = result.hasMore && !result.items.isEmpty
                    loading = false
                    error = nil
                }
            } catch {
                await MainActor.run {
                    self.error = error
                    hasMore = false
                    loading = false
                }
            }
        }
    }
}
