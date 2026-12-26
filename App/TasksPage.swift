import SwiftUI

struct TasksPage: View {
    let store: FocusStore
    let openFocus: () -> Void
    @State private var selectedList: String?
    @State private var filter = "全部"
    @State private var search = ""
    @State private var editing: Todo?
    @State private var deleting: Todo?
    @State private var newList = ""
    @State private var addingList = false

    private var visible: [Todo] {
        store.data.tasks.filter { task in
            let complete = task.isComplete(on: .now, records: store.data.completions)
            let matchesFilter = filter == "全部" || (filter == "已完成" ? complete : !complete)
            return matchesFilter && (selectedList == nil || task.list == selectedList) &&
                (search.isEmpty || task.title.localizedStandardContains(search) || task.note.localizedStandardContains(search))
        }
    }

    var body: some View {
        List {
            Section {
                Picker("清单", selection: $selectedList) {
                    Text("所有清单").tag(nil as String?)
                    ForEach(store.data.lists, id: \.self) { Text($0).tag(Optional($0)) }
                }
                Picker("状态", selection: $filter) {
                    ForEach(["全部", "待完成", "已完成"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("待办状态")
            }

            Section("待办 · \(visible.count)") {
                if visible.isEmpty {
                    ContentUnavailableView("没有匹配的待办", systemImage: "checklist")
                }
                ForEach(visible) { task in
                    taskRow(task)
                        .swipeActions {
                            Button("删除", role: .destructive) { deleting = task }
                            Button("编辑") { editing = task }.tint(Color.orchard)
                        }
                }
            }
        }
        .searchable(text: $search, prompt: "搜索待办")
        .navigationTitle("待办集")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("添加待办", systemImage: "plus") {
                        editing = Todo(title: "", list: selectedList ?? "收件箱")
                    }
                    Button("新建清单", systemImage: "folder.badge.plus") {
                        newList = ""
                        addingList = true
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .accessibilityLabel("新增")
                }
            }
        }
        .sheet(item: $editing) { task in
            TaskEditor(task: task, lists: store.data.lists, save: store.save)
        }
        .alert("新建清单", isPresented: $addingList) {
            TextField("清单名称", text: $newList)
            Button("取消", role: .cancel) {}
            Button("创建") { store.addList(newList) }
        }
        .confirmationDialog("删除待办？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { task in
            Button("删除「\(task.title)」", role: .destructive) { store.delete(task); deleting = nil }
            Button("取消", role: .cancel) { deleting = nil }
        }
    }

    private func taskRow(_ task: Todo) -> some View {
        let complete = task.isComplete(on: .now, records: store.data.completions)
        return HStack(spacing: 8) {
            Button {
                store.toggle(task)
            } label: {
                Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(complete ? "标记为待完成" : "标记为已完成")
            Button {
                editing = task
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(task.title)
                        .foregroundStyle(.primary)
                        .strikethrough(complete)
                    Text("\(task.list) · \(task.mode.title)\(task.repeatDaily ? " · 每天" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if task.dailyGoal > 0,
                       let day = Calendar.current.dateInterval(of: .day, for: .now) {
                        let seconds = store.data.seconds(in: day, taskID: task.id)
                        Text("今日 \(minutesLabel(seconds)) / \(task.dailyGoal) 分钟")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            Button {
                store.start(task)
                if store.data.current?.taskID == task.id { openFocus() }
            } label: {
                Image(systemName: "play.circle").font(.title2).frame(width: 44, height: 44)
            }
            .disabled(store.data.current != nil)
            .accessibilityLabel("开始计时")
        }
        .buttonStyle(.borderless)
    }
}

private struct TaskEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var task: Todo
    let lists: [String]
    let save: (Todo) -> Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("待办") {
                    TextField("名称", text: $task.title)
                    Picker("清单", selection: $task.list) {
                        ForEach(lists, id: \.self) { Text($0) }
                    }
                    TextField("备注", text: $task.note, axis: .vertical).lineLimit(2...5)
                }
                Section("专注与目标") {
                    Picker("计时方式", selection: $task.mode) {
                        ForEach(FocusMode.allCases) { Text($0.title).tag($0) }
                    }
                    if task.mode != .stopwatch {
                        Stepper("每轮 \(task.minutes) 分钟", value: $task.minutes, in: 1...180)
                    }
                    Stepper(task.dailyGoal == 0 ? "每日目标关闭" : "每日目标 \(task.dailyGoal) 分钟",
                            value: $task.dailyGoal, in: 0...720, step: 5)
                }
                Section("重复和提醒") {
                    Toggle("每天重复", isOn: $task.repeatDaily)
                    Toggle("定时通知", isOn: Binding(get: { task.reminder != nil },
                        set: { task.reminder = $0 ? .now.addingTimeInterval(3600) : nil }))
                    if let reminder = task.reminder {
                        DatePicker("提醒时间", selection: Binding(get: { task.reminder ?? reminder }, set: { task.reminder = $0 }),
                                   displayedComponents: task.repeatDaily ? .hourAndMinute : [.date, .hourAndMinute])
                    }
                }
            }
            .navigationTitle("编辑待办")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        if save(task) { dismiss() }
                    }
                    .disabled(task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
