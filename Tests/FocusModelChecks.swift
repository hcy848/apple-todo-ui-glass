import Foundation

@main
enum FocusModelChecks {
    static func main() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let task = Todo(title: "阅读")
        var initial = Session(taskID: task.id, title: task.title, mode: .pomodoro,
                              focusSeconds: 1_500, shortBreak: 300, longBreak: 900,
                              rounds: 2, runningSince: start)
        initial.pause(at: start.addingTimeInterval(120))
        precondition(initial.elapsed(at: start.addingTimeInterval(9_000)) == 120)
        precondition(initial.deadline == nil)
        let resume = start.addingTimeInterval(300)
        initial.runningSince = resume
        let deadline = resume.addingTimeInterval(1_380)
        precondition(initial.deadline == deadline)
        precondition(initial.elapsedAnchor == resume.addingTimeInterval(-120))

        var state = Snapshot(current: initial)
        let payload = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(Snapshot.self, from: payload)
        precondition(restored.current?.deadline == deadline)
        state.finish(at: deadline.addingTimeInterval(10_000), advance: true)
        precondition(state.history.count == 1 && state.history[0].seconds == 1_500)
        precondition(state.history[0].end == deadline)
        precondition(state.current?.phase == .rest && state.current?.limit == 300)

        state.finish(at: deadline, advance: true)
        precondition(state.history.count == 1)
        precondition(state.current?.phase == .focus && state.current?.round == 2)
        state.current?.runningSince = deadline
        state.finish(at: deadline.addingTimeInterval(1_500), advance: true)
        precondition(state.current?.limit == 900)
        precondition(state.history.count == 2)

        let boundary = resume.addingTimeInterval(240)
        let before = DateInterval(start: start, end: boundary)
        let after = DateInterval(start: boundary, end: deadline)
        precondition(state.seconds(in: before, taskID: task.id) == 360)
        precondition(state.seconds(in: after, taskID: task.id) == 1_140)
        precondition(state.seconds(in: before, taskID: UUID()) == 0)

        var recurring = Todo(title: "早读", repeatDaily: true)
        let completions = [DayCompletion(taskID: recurring.id, date: start)]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        precondition(recurring.isComplete(on: start, records: completions, calendar: calendar))
        precondition(!recurring.isComplete(on: start.addingTimeInterval(86_400), records: completions, calendar: calendar))
        recurring.repeatDaily = false
        precondition(!recurring.isComplete(on: start, records: completions, calendar: calendar))

        var stopwatch = initial
        stopwatch.mode = .stopwatch
        stopwatch.spans = []
        stopwatch.runningSince = start
        state.current = stopwatch
        state.finish(at: start.addingTimeInterval(65), advance: false)
        precondition(state.current == nil && state.history.last?.seconds == 65)
        precondition(clock(3_665) == "01:01:05")
        print("Focus model checks passed")
    }
}
