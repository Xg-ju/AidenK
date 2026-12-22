import SwiftUI

// MARK: - 生日

/// 生日编辑：选年月日，星座自动算；清空后星座一起消失。
struct ProfileBirthdaySheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var day = ProfileBirthdaySheet.defaultDay

    static var defaultDay: Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2004, month: 1, day: 2)) ?? Date()
    }

    /// 合理区间：1900 年至今，未来日期不可选。
    private var range: ClosedRange<Date> {
        let start = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1900, month: 1, day: 1)) ?? Date()
        return start...Date()
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                DatePicker("生日", selection: $day, in: range, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .font(.system(size: 15))

                HStack(spacing: 6) {
                    Text("星座")
                        .font(.system(size: 13))
                        .foregroundStyle(STVTheme.textSecondary)
                    Text(LocalProfileStore.zodiacName(for: day))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(STVTheme.accentPrimary)
                }

                if store.birthday != nil {
                    Button(role: .destructive) {
                        store.birthday = nil
                        dismiss()
                    } label: {
                        Text("清空生日")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(STVTheme.danger)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }
            .padding(18)
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("生日")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.birthday = day
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if let saved = store.birthday { day = saved }
        }
    }
}

// MARK: - MBTI

/// MBTI 选择：16 型网格，可清空；行里只显示「·INTP」，不写「MBTI」字样。
struct ProfileMBTISheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(LocalProfileStore.mbtiTypes, id: \.self) { type in
                            let on = store.mbti == type
                            Button {
                                DS.tick()
                                store.mbti = type
                                dismiss()
                            } label: {
                                Text(type)
                                    .font(.system(size: 14, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(on ? STVTheme.accentOnPrimary : STVTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(on ? STVTheme.accentPrimary : STVTheme.glassBackground,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if store.mbti != nil {
                        Button(role: .destructive) {
                            store.mbti = nil
                            dismiss()
                        } label: {
                            Text("清空 MBTI")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(STVTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("MBTI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - 统一「个人资料与展示设置」

/// 「我的」资料区 / 徽章区的统一入口：昵称、签名、生日、MBTI 就地改，
/// 头像、个性标签、佩戴徽章跳各自弹窗。这里只做入口，不铺开完整展示设置。
struct ProfileShowcaseSheet: View {
    @ObservedObject private var store = LocalProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draftName = ""
    @State private var draftSignature = ""
    @State private var showAvatar = false
    @State private var showTags = false
    @State private var showBadges = false
    @State private var showBirthday = false
    @State private var showMBTI = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        Button {
                            DS.tick()
                            showAvatar = true
                        } label: {
                            AvatarView(size: 56)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("头像").font(.system(size: 15, weight: .medium))
                                .foregroundStyle(STVTheme.textPrimary)
                            Text("形状、头像框与裁剪").font(.system(size: 11))
                                .foregroundStyle(STVTheme.textTertiary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(STVTheme.textTertiary)
                    }
                    .padding(14)
                    .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    field(title: "昵称", text: $draftName, placeholder: "昵称")

                    VStack(alignment: .leading, spacing: 6) {
                        Text("个性签名").font(.system(size: 11)).foregroundStyle(STVTheme.textTertiary)
                        TextField("点击添加个性签名...", text: $draftSignature, axis: .vertical)
                            .font(.system(size: 14))
                            .lineLimit(1...3)
                            .padding(10)
                            .background(STVTheme.glassBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onChange(of: draftSignature) { v in
                                if v.count > LocalProfileStore.signatureLimit {
                                    draftSignature = String(v.prefix(LocalProfileStore.signatureLimit))
                                }
                            }
                    }

                    row(title: "生日", value: store.birthdayText.map { "\($0) \(store.zodiac ?? "")" } ?? "未设置") {
                        showBirthday = true
                    }
                    row(title: "MBTI", value: store.mbti ?? "未设置") {
                        showMBTI = true
                    }
                    row(title: "个性标签", value: store.tags.isEmpty ? "未设置" : "\(store.tags.count) 个") {
                        showTags = true
                    }
                    row(title: "佩戴徽章", value: "\(AchievementCenter.shared.wornBadges.count)/\(AchievementCenter.shared.wornLimit)") {
                        showBadges = true
                    }
                }
                .padding(18)
            }
            .background(STVTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("个人资料与展示设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        store.rename(draftName)
                        store.setSignature(draftSignature)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showAvatar) { AvatarEditorSheet() }
            .sheet(isPresented: $showTags) { TagsEditorSheet() }
            .sheet(isPresented: $showBadges) { AchievementsView() }
            .sheet(isPresented: $showBirthday) { ProfileBirthdaySheet() }
            .sheet(isPresented: $showMBTI) { ProfileMBTISheet() }
        }
        .presentationDetents([.large])
        .onAppear {
            draftName = store.nickname
            draftSignature = store.signature
        }
    }

    private func field(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(STVTheme.textTertiary)
            TextField(placeholder, text: text)
                .font(.system(size: 14))
                .padding(10)
                .background(STVTheme.glassBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func row(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button {
            DS.tick()
            action()
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(STVTheme.textPrimary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(STVTheme.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(STVTheme.textTertiary)
            }
            .padding(13)
            .background(STVTheme.bgCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
