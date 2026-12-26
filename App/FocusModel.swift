import Foundation

enum FocusMode: String, Codable, CaseIterable, Identifiable {
    case countdown, stopwatch, pomodoro
    var id: Self { self }
    var title: String {
        switch self {
        case .countdown: "倒计时"
        case .stopwatch: "正计时"
        case .pomodoro: "番茄循环"
        }
    }
}

struct Todo: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var list = "收件箱"
    var completed = false
    var mode: FocusMode = .pomodoro
    var minutes = 25
    var dailyGoal = 0
    var reminder: Date? = nil
    var repeatDaily = false
    var note = ""

    func isComplete(on date: Date, records: [DayCompletion], calendar: Calendar = .current) -> Bool {
        repeatDaily ? records.contains { $0.taskID == id && calendar.isDate($0.date, inSameDayAs: date) } : completed
    }
}

struct DayCompletion: Codable, Equatable {
    var taskID: UUID
    var date: Date
    var syncID: UUID?
}

struct Preferences: Codable {
    var shortBreak = 5
    var longBreak = 15
    var rounds = 4
    var dayGoal = 60
    var liveActivity = true
    var hideActivityTitle = false
    var notifications = true
    var pauseOutside = false
    var sound = false
    var volume = 0.6
    var theme = "自动"
}

enum Phase: String, Codable {
    case focus, rest
}

struct Span: Codable, Equatable {
    var start: Date
    var end: Date
    var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }

    func seconds(in interval: DateInterval) -> TimeInterval {
        max(0, min(end, interval.end).timeIntervalSince(max(start, interval.start)))
    }
}

struct Session: Identifiable, Codable {
    var id = UUID()
    var taskID: UUID?
    var title: String
    var mode: FocusMode
    var focusSeconds: Int
    var shortBreak: Int
    var longBreak: Int
    var rounds: Int
    var round = 1
    var phase: Phase = .focus
    var spans: [Span] = []
    var runningSince: Date?

    var limit: Int {
        if phase == .rest { return round.isMultiple(of: rounds) ? longBreak : shortBreak }
        return mode == .stopwatch ? 8 * 60 * 60 : focusSeconds
    }

    var recorded: TimeInterval { spans.reduce(0) { $0 + $1.seconds } }
    var deadline: Date? { runningSince?.addingTimeInterval(max(0, Double(limit) - recorded)) }
    var elapsedAnchor: Date? { runningSince?.addingTimeInterval(-recorded) }

    func elapsed(at now: Date) -> TimeInterval {
        let running = runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min(Double(limit), recorded + running)
    }

    mutating func pause(at now: Date) {
        guard let start = runningSince, let deadline else { return }
        let end = min(now, deadline)
        if start < end { spans.append(Span(start: start, end: end)) }
        runningSince = nil
    }

    func nextPhase() -> Session? {
        guard mode == .pomodoro else { return nil }
        var next = self
        next.id = UUID()
        next.spans = []
        next.runningSince = nil
        if phase == .focus {
            next.phase = .rest
        } else {
            next.phase = .focus
            next.round += 1
        }
        return next
    }
}

struct FocusRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var taskID: UUID?
    var title: String
    var spans: [Span]
    var seconds: TimeInterval { spans.reduce(0) { $0 + $1.seconds } }
    var end: Date { spans.last?.end ?? .distantPast }
}

struct Snapshot: Codable {
    var tasks: [Todo] = []
    var lists = ["收件箱", "学习", "工作", "生活"]
    var completions: [DayCompletion] = []
    var history: [FocusRecord] = []
    var current: Session?
    var preferences = Preferences()
    var replica: SyncReplica?

    mutating func finish(at date: Date, advance: Bool) {
        guard var session = current else { return }
        session.pause(at: date)
        if session.phase == .focus && session.recorded > 0 {
            history.append(FocusRecord(id: session.id, taskID: session.taskID, title: session.title, spans: session.spans))
        }
        current = advance ? session.nextPhase() : nil
    }

    func seconds(in interval: DateInterval, taskID: UUID? = nil) -> TimeInterval {
        history.reduce(0) { total, record in
            guard taskID == nil || record.taskID == taskID else { return total }
            return total + record.spans.reduce(0) { $0 + $1.seconds(in: interval) }
        }
    }
}

func clock(_ seconds: Int, alwaysHours: Bool = false) -> String {
    let seconds = max(0, seconds)
    if seconds >= 3600 || alwaysHours {
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
    return String(format: "%02d:%02d", seconds / 60, seconds % 60)
}

func minutesLabel(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    if minutes == 0 && seconds > 0 { return "\(Int(seconds)) 秒" }
    if minutes < 60 { return "\(minutes) 分钟" }
    return "\(minutes / 60) 小时 \(minutes % 60) 分"
}
