import Foundation

struct SyncStamp: Codable, Comparable {
    let serial: Int64
    let device: UUID

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.serial != rhs.serial { return lhs.serial < rhs.serial }
        return lhs.device.uuidString < rhs.device.uuidString
    }
}

struct SyncEntry<Value: Codable & Equatable>: Codable, Equatable {
    let stamp: SyncStamp
    let value: Value?
}

struct SyncPlan: Codable, Equatable {
    var shortBreak: Int
    var longBreak: Int
    var rounds: Int
    var dayGoal: Int

    init(_ preferences: Preferences) {
        shortBreak = preferences.shortBreak
        longBreak = preferences.longBreak
        rounds = preferences.rounds
        dayGoal = preferences.dayGoal
    }

    func apply(to preferences: inout Preferences) {
        preferences.shortBreak = min(max(shortBreak, 1), 60)
        preferences.longBreak = min(max(longBreak, 1), 120)
        preferences.rounds = min(max(rounds, 1), 12)
        preferences.dayGoal = min(max(dayGoal, 5), 720)
    }
}

struct SyncDocument: Codable, Equatable {
    var schema = 1
    var tasks: [String: SyncEntry<Todo>] = [:]
    var lists: [String: SyncEntry<String>] = [:]
    var completions: [String: SyncEntry<DayCompletion>] = [:]
    var history: [String: SyncEntry<FocusRecord>] = [:]
    var plan: SyncEntry<SyncPlan>?

    var serial: Int64 {
        let maxima = [tasks.values.map(\.stamp.serial).max(),
                      lists.values.map(\.stamp.serial).max(),
                      completions.values.map(\.stamp.serial).max(),
                      history.values.map(\.stamp.serial).max(), plan?.stamp.serial]
        return maxima.compactMap { $0 }.max() ?? 0
    }

    mutating func merge(_ other: Self) {
        tasks.merge(other.tasks, uniquingKeysWith: newer)
        lists.merge(other.lists, uniquingKeysWith: newer)
        completions.merge(other.completions, uniquingKeysWith: newer)
        history.merge(other.history, uniquingKeysWith: newer)
        if let remote = other.plan { plan = plan.map { newer($0, remote) } ?? remote }
    }

    private func newer<Value>(_ left: SyncEntry<Value>, _ right: SyncEntry<Value>) -> SyncEntry<Value> {
        left.stamp < right.stamp ? right : left
    }

    func materialize(into snapshot: inout Snapshot) {
        let taskValues = tasks.values.compactMap(\.value)
        snapshot.tasks = ordered(local: snapshot.tasks, merged: taskValues, id: { $0.id.uuidString })
        let listValues = lists.values.compactMap(\.value).sorted()
        snapshot.lists = ordered(local: snapshot.lists, merged: listValues, id: { $0 })
        snapshot.completions = completions.values.compactMap(\.value)
        snapshot.history = history.values.compactMap(\.value).sorted { ($0.end, $0.id.uuidString) < ($1.end, $1.id.uuidString) }
        plan?.value?.apply(to: &snapshot.preferences)
    }

    private func ordered<Value>(local: [Value], merged: [Value], id: (Value) -> String) -> [Value] {
        var remaining = Dictionary(merged.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        let localOrder = local.compactMap { remaining.removeValue(forKey: id($0)) }
        return localOrder + remaining.keys.sorted().compactMap { remaining[$0] }
    }
}

struct SyncReplica: Codable, Equatable {
    let device: UUID
    var document = SyncDocument()

    private enum CodingKeys: String, CodingKey { case document, device }

    init() { device = UUID() }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(device: try values.decode(UUID.self, forKey: .device),
                  document: try values.decode(SyncDocument.self, forKey: .document))
    }

    private init(device: UUID, document: SyncDocument) {
        self.device = device
        self.document = document
    }

    mutating func capture(_ snapshot: inout Snapshot) {
        for index in snapshot.completions.indices where snapshot.completions[index].syncID == nil {
            snapshot.completions[index].syncID = UUID()
        }
        let stamp = SyncStamp(serial: document.serial + 1, device: device)
        let tasks = snapshot.tasks.map { ($0.id.uuidString, $0) }
        let lists = snapshot.lists.map { ($0, $0) }
        let completions = snapshot.completions.compactMap { item in item.syncID.map { ($0.uuidString, item) } }
        let history = snapshot.history.map { ($0.id.uuidString, $0) }
        Self.capture(tasks, into: &document.tasks, stamp: stamp)
        Self.capture(lists, into: &document.lists, stamp: stamp)
        Self.capture(completions, into: &document.completions, stamp: stamp)
        Self.capture(history, into: &document.history, stamp: stamp)
        let plan = SyncPlan(snapshot.preferences)
        if document.plan?.value != plan {
            // Unmodified defaults on a new device must not replace a previously synced plan.
            if document.plan != nil || plan != SyncPlan(Preferences()) {
                document.plan = SyncEntry(stamp: stamp, value: plan)
            }
        }
    }

    private static func capture<Value>(_ values: [(String, Value)],
                                       into entries: inout [String: SyncEntry<Value>], stamp: SyncStamp) {
        let observed = Dictionary(values, uniquingKeysWith: { _, latest in latest })
        for (key, value) in observed where entries[key]?.value != value {
            entries[key] = SyncEntry(stamp: stamp, value: value)
        }
        for key in Array(entries.keys) where observed[key] == nil && entries[key]?.value != nil {
            entries[key] = SyncEntry(stamp: stamp, value: nil)
        }
    }
}
