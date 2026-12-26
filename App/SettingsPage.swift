import SwiftUI
import UniformTypeIdentifiers

struct SettingsPage: View {
    let store: FocusStore
    @State private var importing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileHeader
                GlassPanel {
                    Text("我的").font(.headline).foregroundStyle(.secondary)
                    NavigationLink { GitHubSyncDetail(store: store) } label: {
                        settingsRow("账号与云同步", subtitle: store.syncRepository ?? "连接 GitHub 私有仓库，在设备间同步", icon: "icloud.fill", tint: .cyan, trailing: store.syncRepository == nil ? "未连接" : "已连接")
                    }
                    Divider()
                    NavigationLink { InsightsPage(store: store) } label: {
                        settingsRow("历史时间轴", subtitle: "查看每一次专注记录", icon: "timeline.selection", tint: .cyan)
                    }
                    Divider()
                    settingsRow("未来倒计时", subtitle: "为重要日期建立倒数目标", icon: "target", tint: .teal)
                    Divider()
                    settingsRow("自习室与愿望墙", subtitle: "专注计划与目标管理", icon: "chart.bar.fill", tint: .pink)
                }

                GlassPanel {
                    Text("外观与主题").font(.headline).foregroundStyle(.secondary)
                    settingsRow("背景海报和外观", subtitle: "待办和专注背景 · 深色模式", icon: "photo.fill", tint: .pink)
                    Divider()
                    HStack {
                        Label("主题模式", systemImage: "paintpalette.fill")
                        Spacer()
                        Picker("主题模式", selection: setting(\.theme)) {
                            ForEach(["自动", "浅色", "深色"], id: \.self) { Text($0) }
                        }.labelsHidden().pickerStyle(.menu)
                    }
                    Divider()
                    settingsRow("自定义底栏模块", subtitle: "选择常用功能与首页布局", icon: "square.grid.2x2.fill", tint: .cyan)
                }

                GlassPanel {
                    Text("专注计时").font(.headline).foregroundStyle(.secondary)
                    Toggle("离开应用时暂停", isOn: setting(\.pauseOutside))
                    Stepper("短休息时间：\(store.data.preferences.shortBreak) 分钟", value: setting(\.shortBreak), in: 1...60)
                    Stepper("长休息时间：\(store.data.preferences.longBreak) 分钟", value: setting(\.longBreak), in: 1...120)
                    Stepper("每 \(store.data.preferences.rounds) 轮长休息", value: setting(\.rounds), in: 1...12)
                    Stepper("每日专注目标：\(store.data.preferences.dayGoal) 分钟", value: setting(\.dayGoal), in: 5...720, step: 5)
                    Toggle("灵动岛与锁屏实时活动", isOn: setting(\.liveActivity))
                    Toggle("隐藏实时活动中的任务名称", isOn: setting(\.hideActivityTitle))
                    Toggle("计时结束时提醒", isOn: setting(\.notifications))
                    Button("开启通知权限", systemImage: "bell.badge") { Task { await store.askNotifications() } }
                }

                GlassPanel {
                    Text("更多功能").font(.headline).foregroundStyle(.secondary)
                    Toggle("专注时播放雨声", isOn: setting(\.sound)).disabled(!store.hasAmbience)
                    if store.hasAmbience {
                        Slider(value: Binding(get: { store.data.preferences.volume }, set: store.setVolume), in: 0...1) { Text("音量") }
                    }
                    Button("导入本机音频", systemImage: "waveform") { importing = true }
                    #if APPLETODO_HEALTHKIT
                    HealthExport(records: store.data.history)
                    #endif
                    Divider()
                    settingsRow("使用帮助与隐私政策", subtitle: "了解苹果todo的使用方式", icon: "book.closed.fill", tint: .secondary)
                    settingsRow("常见问题与建议反馈", subtitle: "告诉我们你希望改进的地方", icon: "questionmark.circle.fill", tint: .secondary)
                }
                Text("苹果todo · 专注每一刻")
                    .font(.caption).foregroundStyle(.tertiary).padding(.vertical, 12)
            }
            .padding(18)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Color.workspaceBackground)
        .navigationTitle("我的")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            if case let .success(url) = result { store.installAmbience(from: url) }
        }
    }

    private var profileHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("苹果todo").font(.title.bold())
                    Text("把每一天凝作璀璨微光").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "leaf.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.orchard)
                    .frame(width: 62, height: 62)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.98, green: 0.83, blue: 0.65), Color(red: 0.88, green: 0.82, blue: 0.95)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 26))
    }

    private func settingsRow(_ title: String, subtitle: String, icon: String, tint: Color, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    private func setting<Value>(_ path: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { store.data.preferences[keyPath: path] },
                set: { value in store.configure { $0[keyPath: path] = value } })
    }
}

private struct GitHubSyncDetail: View {
    let store: FocusStore
    var body: some View {
        Form { GitHubSyncSection(store: store) }
            .navigationTitle("备份｜恢复｜云同步")
    }
}
