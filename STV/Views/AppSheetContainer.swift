import SwiftUI

/// 统一弹窗容器：所有 sheet / 模态都从这里出，不再各写一套 `NavigationStack + ScrollView`。
///
/// 固定三层结构：
/// 1. 顶部标题栏（关闭 / 标题 / 完成）——在 `DSSheet` 的 `SheetBars` 里，**不在** ScrollView 内，上滑不会滚走；
/// 2. 中间唯一滚动区——只滚内容，高度由 detent 固定（默认 85% 屏高），内容再多也不会把弹窗撑成整屏；
/// 3. 底部留白 24pt + 系统安全区——最后一项（「更多局部字体设置」、保存 / 删除按钮）能完整滚出并点击。
///
/// 背景由 `dsSheetChrome` 提供不透明语义表面色（`STVTheme.sheet`），
/// 自定义背景图只在根视图最底层画一次，弹窗内部不会再透出背景大图。
struct AppSheetContainer<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    /// 默认 85% 屏高：够放长列表，又不会一上来就顶到整屏。
    var detents: Set<PresentationDetent> = [.fraction(0.85)]
    var closeID: String? = nil
    var onClose: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        DSSheet(title, subtitle: subtitle, closeID: closeID, onClose: onClose) {
            ScrollView {
                content()
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .dsSheetChrome(detents)
    }
}

extension AppSheetContainer {
    init(_ title: String,
         subtitle: String? = nil,
         detents: Set<PresentationDetent> = [.fraction(0.85)],
         onClose: (() -> Void)? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.detents = detents
        self.closeID = nil
        self.onClose = onClose
        self.content = content
    }
}
