import SwiftUI

struct HomePage: View {
    let store: FocusStore
    let openInsights: () -> Void
    let openSettings: () -> Void
    @State private var adding = false
    @State private var quickMenu = false
    @State private var showFocus = false
    @State private var selectedTask: Todo?
    @State private var draft = Todo(title: "")

    private var pending: [Todo] {
        store.data.tasks.filter { !$0.isComplete(on: .now, records: store.data.completions) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.80, green: 0.87, blue: 0.78),
                                    Color(red: 0.91, green: 0.94, blue: 0.88),
                                    Color.workspaceBackground], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 15) {
                    header
                    if let current = store.data.current {
                        activeSession(current)
                    }
                    if pending.isEmpty {
                        ContentUnavailableView {
                            Label("今天也可以从一点点开始", systemImage: "leaf")
                        } description: {
                            Text("点击右上角 + 添加一个待办，或创建你的第一个专注计划。")
                        } actions: {
                            Button("添加待办") { prepareNew(); adding = true }.buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 70)
                    } else {
                        ForEach(pending) { task in taskCard(task) }
                    }
                    if !store.data.tasks.filter({ $0.isComplete(on: .now, records: store.data.completions) }).isEmpty {
                        completedSummary
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 30)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("待办")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showFocus = true } label: {
                    Image(systemName: "clock.badge")
                }.accessibilityLabel("专注计时")
                Button { prepareNew(); adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("添加待办")
                Menu {
                    Button("目标倒计时", systemImage: "target") { prepareNew(); draft.mode = .countdown; adding = true }
                    Button("数据统计", systemImage: "chart.pie") { openInsights() }
                    Button("专注计时", systemImage: "timer") { showFocus = true }
                    Button("专注设置", systemImage: "slider.horizontal.3") { openSettings() }
                } label: { Image(systemName: "ellipsis") }
            }
        }
        .sheet(isPresented: $adding) { addSheet }
        .sheet(isPresented: $showFocus) {
            NavigationStack { FocusPage(store: store, openTasks: { showFocus = false })
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showFocus = false } } }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.month(.wide).day().weekday(.wide).locale(Locale(identifier: "zh_CN"))))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text("把今天，过成喜欢的样子。")
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.focusInk)
            }
            Spacer()
            if store.syncRunning {
                ProgressView().controlSize(.small)
            } else if store.syncRepository != nil {
                Image(systemName: "checkmark.icloud.fill").foregroundStyle(.green)
                    .accessibilityLabel("已连接同步")
            }
        }
        .padding(.horizontal, 4).padding(.bottom, 3)
    }

    private func taskCard(_ task: Todo) -> some View {
        GlassPanel(radius: 22) {
            HStack(alignment: .center, spacing: 14) {
                Button { store.toggle(task) } label: {
                    Image(systemName: task.isComplete(on: .now, records: store.data.completions) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 25, weight: .regular))
                        .foregroundStyle(Color.orchard)
                        .frame(width: 34, height: 44)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 7) {
                    Text(task.title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                    HStack(spacing: 7) {
                        Text(task.list)
                        Text("·")
                        Text(task.mode.title)
                        if task.repeatDaily { Text("· 每天") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    if task.dailyGoal > 0, let day = Calendar.current.dateInterval(of: .day, for: .now) {
                        let seconds = store.data.seconds(in: day, taskID: task.id)
                        ProgressView(value: min(seconds, Double(task.dailyGoal * 60)), total: Double(task.dailyGoal * 60))
                            .tint(Color.orchard)
                        Text("今日专注 \(minutesLabel(seconds)) / \(task.dailyGoal) 分钟")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                Button {
                    store.start(task)
                    showFocus = store.data.current?.taskID == task.id
                } label: {
                    Text("开始").font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 11)
                        .background(Color.orchard, in: Capsule())
                }
                .disabled(store.data.current != nil)
            }
        }
        .contextMenu {
            Button("编辑", systemImage: "pencil") { draft = task; adding = true }
            Button("开始专注", systemImage: "play.fill") { store.start(task); showFocus = true }
            Button("完成", systemImage: "checkmark") { store.toggle(task) }
            Button("删除", systemImage: "trash", role: .destructive) { store.delete(task) }
        }
    }

    private func activeSession(_ session: Session) -> some View {
        Button { showFocus = true } label: {
            GlassPanel(radius: 24) {
                HStack {
                    Label(session.phase == .rest ? "正在休息" : "正在专注", systemImage: session.phase == .rest ? "cup.and.saucer.fill" : "timer")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.orchard)
                    Spacer()
                    Text(session.runningSince == nil ? "已暂停" : "查看计时")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(session.title).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(alignment: .firstTextBaseline) {
                        Text(clock(Int(session.elapsed(at: context.date)), alwaysHours: true))
                            .font(.system(size: 30, weight: .medium, design: .rounded).monospacedDigit())
                        Spacer()
                        Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    private var completedSummary: some View {
        GlassPanel {
            Label("今日已完成", systemImage: "checkmark.seal.fill").font(.headline)
            Text("\(store.data.tasks.filter { $0.isComplete(on: .now, records: store.data.completions) }.count) 项任务")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var addSheet: some View {
        NavigationStack {
            Form {
                Section("添加待办") {
                    TextField("请输入事项名称", text: $draft.title)
                    Picker("清单", selection: $draft.list) {
                        ForEach(store.data.lists, id: \.self) { Text($0) }
                    }
                }
                Section("计时设置") {
                    Picker("专注类型", selection: $draft.mode) {
                        ForEach(FocusMode.allCases) { Text($0.title).tag($0) }
                    }
                    if draft.mode != .stopwatch {
                        Stepper("每轮 \(draft.minutes) 分钟", value: $draft.minutes, in: 1...180)
                    }
                    Stepper("每日目标 \(draft.dailyGoal) 分钟", value: $draft.dailyGoal, in: 0...720, step: 5)
                    Toggle("每天重复", isOn: $draft.repeatDaily)
                }
                Section("备注") { TextField("添加备注", text: $draft.note, axis: .vertical).lineLimit(2...5) }
            }
            .navigationTitle("添加待办")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { adding = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { if store.save(draft) { adding = false } }
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func prepareNew() { draft = Todo(title: "", list: "收件箱") }
}
