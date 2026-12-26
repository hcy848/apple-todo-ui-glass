import SwiftUI

struct FocusPage: View {
    let store: FocusStore
    let openTasks: () -> Void
    @State private var mode: FocusMode = .pomodoro
    @State private var minutes = 25
    @State private var confirmFinish = false
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize = 61.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(Date.now.formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "zh_CN"))))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        clockPanel.frame(minWidth: 410)
                        dashboard.frame(minWidth: 280, maxWidth: 360)
                    }
                    VStack(spacing: 18) {
                        clockPanel
                        dashboard
                    }
                }
            }
            .frame(maxWidth: 1100)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .background(Color.workspaceBackground)
        .navigationTitle("专注")
        .confirmationDialog("结束专注", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("结束并保存时长", role: .destructive) { store.end(advance: false) }
            Button("继续", role: .cancel) {}
        }
    }

    private var clockPanel: some View {
        VStack(spacing: 20) {
            HStack {
                Label(store.data.current?.phase == .rest ? "休息时间" : "专注计时", systemImage: "circle.dotted")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let run = store.data.current, run.mode == .pomodoro {
                    Text("第 \(run.round) 轮").font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(Color.focusMint)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                timerFace(at: context.date, session: store.data.current)
            }
            if let session = store.data.current {
                ViewThatFits {
                    HStack(spacing: 10) { timerActions(session) }
                    VStack(spacing: 10) { timerActions(session) }
                }
            } else {
                Picker("计时方式", selection: $mode) {
                    ForEach(FocusMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(Color.focusMint)
                .accessibilityLabel("计时方式")
                if mode != .stopwatch {
                    Stepper("每轮 \(minutes) 分钟", value: $minutes, in: 1...180)
                        .foregroundStyle(.white)
                }
                Button {
                    store.startQuick(mode: mode, minutes: minutes)
                } label: {
                    Label("开始专注", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FocusActionStyle(prominent: true))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 30)
                .fill(LinearGradient(colors: [.focusInk, Color(red: 0.20, green: 0.29, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .environment(\.colorScheme, .dark)
    }

    private func timerFace(at date: Date, session: Session?) -> some View {
        let elapsed = session.map { $0.elapsed(at: date) } ?? 0
        let limit = session?.limit ?? minutes * 60
        let stopwatch = (session?.mode ?? mode) == .stopwatch
        let displayed = stopwatch ? Int(elapsed) : max(0, limit - Int(elapsed))
        return VStack(spacing: 13) {
            Text(session?.title ?? "自由专注")
                .font(.headline)
                .lineLimit(2)
            Text(clock(displayed))
                .font(.system(size: clockSize, weight: .light, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.38)
                .monospacedDigit()
                .accessibilityLabel(stopwatch ? "已用 \(minutesLabel(elapsed))" : "剩余 \(minutesLabel(Double(displayed)))")
            if !stopwatch {
                ProgressView(value: elapsed, total: Double(limit))
                    .tint(Color.focusMint)
                    .accessibilityLabel("本轮进度")
                if session != nil {
                    Text("已用 \(clock(Int(elapsed)))")
                        .font(.caption.monospacedDigit())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func timerActions(_ session: Session) -> some View {
        Button {
            store.toggleTimer()
        } label: {
            Label(session.runningSince == nil ? (session.spans.isEmpty ? "开始" : "继续") : "暂停",
                  systemImage: session.runningSince == nil ? "play.fill" : "pause.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(FocusActionStyle(prominent: true))
        if session.mode == .pomodoro {
            Button {
                store.end(advance: true)
            } label: {
                Label(session.phase == .rest ? "跳过休息" : "本轮结束", systemImage: "forward.end")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FocusActionStyle(prominent: false))
        }
        Button {
            confirmFinish = true
        } label: {
            Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity)
        }
        .buttonStyle(FocusActionStyle(prominent: false))
    }

    private var dashboard: some View {
        VStack(spacing: 18) {
            Panel {
                Text("今日目标").font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let day = Calendar.current.dateInterval(of: .day, for: context.date)
                    let recorded = day.map { store.data.seconds(in: $0) } ?? 0
                    let goal = Double(store.data.preferences.dayGoal * 60)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(minutesLabel(recorded))
                            .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        ProgressView(value: min(recorded, goal), total: goal)
                            .accessibilityLabel("今日专注目标")
                        Text("目标 \(store.data.preferences.dayGoal) 分钟 · 已保存时长")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Panel {
                HStack {
                    Text("下一项待办").font(.headline)
                    Spacer()
                    Button("全部", action: openTasks)
                }
                let upcoming = store.data.tasks.filter { !$0.isComplete(on: .now, records: store.data.completions) }
                if upcoming.isEmpty {
                    Text("添加待办后，可直接为它开始计时。")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(upcoming.prefix(4))) { task in
                        Button {
                            store.start(task)
                        } label: {
                            HStack {
                                Text(task.title).lineLimit(1)
                                Spacer(minLength: 8)
                                Image(systemName: "play.circle")
                            }
                            .frame(minHeight: 40)
                        }
                        .disabled(store.data.current != nil)
                    }
                }
            }
        }
    }
}

private struct FocusActionStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9)
            .padding(.vertical, 13)
            .foregroundStyle(prominent ? Color.focusInk : .white)
            .background(prominent ? Color.focusMint : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
