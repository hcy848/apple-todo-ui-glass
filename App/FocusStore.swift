import ActivityKit
import AVFoundation
import Observation
import SwiftUI
import UserNotifications

@MainActor
@Observable
final class FocusStore {
    private(set) var data = Snapshot()
    private(set) var issue: String?
    private(set) var syncRepository: String?
    private(set) var syncStatus: String?
    private(set) var syncRunning = false
    private var syncJob: Task<Void, Never>?
    private var syncDebounce: Task<Void, Never>?
    private var syncAgain = false
    private var connectionVersion = UUID()
    private var readOnly = false
    private var effects: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var audioStop: Task<Void, Never>?
    private let directory = URL.applicationSupportDirectory.appending(path: "AppleTodo", directoryHint: .isDirectory)
    private let center = UNUserNotificationCenter.current()
    static let alarm = "focus-boundary"

    private var file: URL { directory.appending(path: "workspace.json") }
    private var audioFile: URL { directory.appending(path: "ambience") }

    init() {
        reloadSyncConfiguration()
        do {
            let bytes = try Data(contentsOf: file)
            data = try JSONDecoder().decode(Snapshot.self, from: bytes)
        } catch {
            if (error as NSError).code != NSFileReadNoSuchFileError {
                issue = "读取本机数据失败。请检查设备存储。"
                readOnly = true
            }
        }
    }

    func clearIssue() { issue = nil }

    @discardableResult
    private func commit(capture: Bool = true, _ mutation: (inout Snapshot) -> Void) -> Bool {
        guard !readOnly else {
            issue = "数据文件无法读取，暂时无法保存。"
            return false
        }
        var updated = data
        mutation(&updated)
        if capture {
            var replica = updated.replica ?? SyncReplica()
            replica.capture(&updated)
            updated.replica = replica
        }
        let syncChanged = data.replica?.document != updated.replica?.document
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: file, options: .atomic)
            data = updated
            if capture && syncChanged { scheduleSync() }
            return true
        } catch {
            issue = "保存失败，请检查设备存储后重试。"
            return false
        }
    }

    func reloadSyncConfiguration() {
        do {
            syncRepository = try SyncCredentials.read()?.repository
        } catch {
            syncStatus = error.localizedDescription
        }
    }

    func configureSync(repository: String, token: String) -> Bool {
        do {
            let destination = try GitHubDestination(repository: repository, token: token)
            try SyncCredentials.save(destination)
            resetSyncConnection()
            syncRepository = destination.repository
            syncStatus = nil
            syncNow()
            return true
        } catch {
            syncStatus = (error as? LocalizedError)?.errorDescription ?? "保存同步配置失败。"
            return false
        }
    }

    func disconnectSync() {
        do {
            try SyncCredentials.remove()
            resetSyncConnection()
            syncRepository = nil
            syncStatus = nil
        } catch {
            syncStatus = error.localizedDescription
        }
    }

    private func resetSyncConnection() {
        connectionVersion = UUID()
        syncJob?.cancel()
        syncDebounce?.cancel()
        syncRunning = false
        syncAgain = false
    }

    private func scheduleSync() {
        guard syncRepository != nil else { return }
        syncDebounce?.cancel()
        syncDebounce = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.syncNow()
        }
    }

    func syncNow() {
        guard syncRepository != nil, !readOnly else { return }
        guard !syncRunning else {
            syncAgain = true
            return
        }
        if data.replica == nil {
            // Prepare metadata for data created with the previous version.
            var seeded = data
            var replica = SyncReplica()
            replica.capture(&seeded)
            seeded.replica = replica
            guard commit(capture: false, { $0 = seeded }) else { return }
        }
        let version = connectionVersion
        syncRunning = true
        syncJob = Task { [weak self] in
            await self?.performSync(connection: version)
        }
    }

    private func performSync(connection: UUID) async {
        defer {
            if connection == connectionVersion {
                syncRunning = false
                if syncAgain {
                    syncAgain = false
                    scheduleSync()
                }
            }
        }
        do {
            guard let destination = try SyncCredentials.read() else { return }
            let client = GitHubContents(destination: destination) { request in
                let (bytes, response) = try await GitHubRedirectPolicy.session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw GitHubSyncError.other }
                return (bytes, http.statusCode)
            }
            try await client.synchronize { remote in
                guard connection == connectionVersion, var replica = data.replica else {
                    throw CancellationError()
                }
                replica.document.merge(remote)
                if replica != data.replica {
                    let before = Dictionary(data.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    guard commit(capture: false, {
                        replica.document.materialize(into: &$0)
                        $0.replica = replica
                    }) else { throw CocoaError(.fileWriteUnknown) }
                    let after = Dictionary(data.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    for (id, task) in after where before[id] != task { refreshReminder(for: task) }
                    for id in before.keys where after[id] == nil { refreshReminder(for: nil, id: id) }
                }
                return replica.document
            }
            guard connection == connectionVersion, !Task.isCancelled else { return }
            syncStatus = "上次成功同步 " + Date.now.formatted(date: .omitted, time: .shortened)
        } catch {
            guard connection == connectionVersion, !Task.isCancelled else { return }
            syncStatus = (error as? GitHubSyncError)?.errorDescription ?? "暂时无法同步。联网后会再次尝试。"
        }
    }

    func save(_ task: Todo) -> Bool {
        guard !task.title.isEmpty else { return false }
        let previous = data.tasks.first { $0.id == task.id }
        guard commit({ snapshot in
            if let index = snapshot.tasks.firstIndex(where: { $0.id == task.id }) {
                snapshot.tasks[index] = task
            } else {
                snapshot.tasks.append(task)
            }
        }) else { return false }
        if previous?.reminder != task.reminder || previous?.repeatDaily != task.repeatDaily || previous?.title != task.title {
            refreshReminder(for: task)
        }
        return true
    }

    func toggle(_ task: Todo, at date: Date = .now) {
        guard commit({ snapshot in
            guard let index = snapshot.tasks.firstIndex(where: { $0.id == task.id }) else { return }
            if task.repeatDaily {
                if task.isComplete(on: date, records: snapshot.completions) {
                    snapshot.completions.removeAll { $0.taskID == task.id && Calendar.current.isDate($0.date, inSameDayAs: date) }
                } else {
                    snapshot.completions.append(DayCompletion(taskID: task.id, date: date))
                }
            } else {
                snapshot.tasks[index].completed.toggle()
            }
        }) else { return }
        if let updated = data.tasks.first(where: { $0.id == task.id }) {
            refreshReminder(for: updated)
        }
    }

    func delete(_ task: Todo) {
        guard commit({
            $0.tasks.removeAll { $0.id == task.id }
            $0.completions.removeAll { $0.taskID == task.id }
        }) else { return }
        refreshReminder(for: nil, id: task.id)
    }

    func addList(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !data.lists.contains(name) else { return }
        commit { $0.lists.append(name) }
    }

    func configure(_ patch: (inout Preferences) -> Void) {
        guard commit({ patch(&$0.preferences) }) else { return }
        syncEffects()
    }

    func setVolume(_ volume: Double) {
        guard commit({ $0.preferences.volume = volume }) else { return }
        player?.volume = Float(volume)
    }

    func start(_ task: Todo) {
        reconcile()
        guard data.current == nil else { return }
        let prefs = data.preferences
        guard commit({
            $0.current = Session(taskID: task.id, title: task.title, mode: task.mode,
                                 focusSeconds: task.minutes * 60, shortBreak: prefs.shortBreak * 60,
                                 longBreak: prefs.longBreak * 60, rounds: prefs.rounds, runningSince: .now)
        }) else { return }
        syncEffects()
    }

    func startQuick(mode: FocusMode, minutes: Int) {
        reconcile()
        guard data.current == nil else { return }
        let prefs = data.preferences
        guard commit({
            $0.current = Session(taskID: nil, title: "自由专注", mode: mode, focusSeconds: minutes * 60,
                                 shortBreak: prefs.shortBreak * 60, longBreak: prefs.longBreak * 60,
                                 rounds: prefs.rounds, runningSince: .now)
        }) else { return }
        syncEffects()
    }

    func toggleTimer() {
        let previousID = data.current?.id
        reconcile()
        guard let session = data.current, session.id == previousID else { return }
        if commit({
            if session.runningSince == nil { $0.current?.runningSince = .now }
            else { $0.current?.pause(at: .now) }
        }) { syncEffects() }
    }

    func pauseIfOutside() {
        guard data.preferences.pauseOutside, let session = data.current,
              session.phase == .focus, session.runningSince != nil else { return }
        toggleTimer()
    }

    func end(advance: Bool) {
        guard data.current != nil else { return }
        if commit({ $0.finish(at: .now, advance: advance) }) { syncEffects() }
    }

    func reconcile(at date: Date = .now, refresh: Bool = false) {
        if let deadline = data.current?.deadline, date >= deadline {
            if commit({ $0.finish(at: deadline, advance: true) }) { syncEffects() }
        } else if refresh {
            syncEffects()
        }
    }

    func askNotifications() async {
        do {
            if try await center.requestAuthorization(options: [.alert, .sound, .badge]) {
                syncEffects()
                for task in data.tasks { refreshReminder(for: task) }
            } else {
                issue = "通知已关闭，可在系统设置中开启。"
            }
        } catch {
            issue = "暂时无法获取通知权限。"
        }
    }

    private func refreshReminder(for task: Todo?, id: UUID? = nil) {
        guard let id = task?.id ?? id else { return }
        let identifier = "task-\(id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let task, let date = task.reminder, task.repeatDaily || !task.completed else { return }
        guard task.repeatDaily || date > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "待办提醒"
        content.body = task.title
        content.sound = .default
        let units: Set<Calendar.Component> = task.repeatDaily ? [.hour, .minute] : [.year, .month, .day, .hour, .minute]
        let parts = Calendar.current.dateComponents(units, from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: task.repeatDaily)
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger), withCompletionHandler: nil)
    }

    private func syncEffects() {
        let session = data.current
        let prefs = data.preferences
        syncAudio()
        let prior = effects
        effects = Task {
            await prior?.value
            await syncActivity(session: session, preferences: prefs)
            center.removePendingNotificationRequests(withIdentifiers: [Self.alarm])
            guard prefs.notifications, let session, let deadline = session.deadline, deadline > .now else { return }
            let content = UNMutableNotificationContent()
            content.title = session.phase == .focus ? "本轮专注已结束" : "休息已结束"
            content.body = prefs.hideActivityTitle ? "打开苹果todo查看下一步。" : session.title
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: Self.alarm, content: content, trigger: trigger))
            } catch {
                if await center.notificationSettings().authorizationStatus == .authorized {
                    issue = "无法安排计时提醒。"
                }
            }
        }
    }

    private func syncActivity(session: Session?, preferences: Preferences) async {
        let enabled = preferences.liveActivity && ActivityAuthorizationInfo().areActivitiesEnabled
        let matchingID: UUID? = enabled ? session?.id : nil
        let activities = Activity<FocusActivity>.activities
        for activity in activities where activity.attributes.sessionID != matchingID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard enabled, let session else { return }
        let label = preferences.hideActivityTitle ? "苹果todo" : session.title
        let state = FocusActivity.ContentState(label: label, resting: session.phase == .rest,
                                               start: session.elapsedAnchor, end: session.deadline,
                                               frozen: Int(session.elapsed(at: .now)),
                                               waiting: session.runningSince == nil && session.spans.isEmpty)
        let content = ActivityContent(state: state, staleDate: session.deadline)
        if let active = activities.first(where: { $0.attributes.sessionID == session.id }) {
            await active.update(content)
        } else if session.runningSince != nil {
            do {
                _ = try Activity.request(attributes: FocusActivity(sessionID: session.id),
                                         content: content, pushType: nil)
            } catch {
                // ActivityKit can reject a start when the app has already moved to the background.
                // The session remains active and a foreground refresh tries again.
            }
        }
    }

    var hasAmbience: Bool {
        FileManager.default.fileExists(atPath: audioFile.path) || Bundle.main.url(forResource: "Rain", withExtension: "m4a") != nil
    }

    func installAmbience(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let bytes = try Data(contentsOf: url)
            _ = try AVAudioPlayer(data: bytes)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try bytes.write(to: audioFile, options: .atomic)
            player?.stop()
            player = nil
            configure { $0.sound = true }
        } catch {
            issue = "无法读入这份音频。可选用设备上的 M4A、MP3 或 WAV 文件。"
        }
    }

    private func syncAudio() {
        audioStop?.cancel()
        audioStop = nil
        guard data.preferences.sound, let session = data.current, session.phase == .focus,
              let deadline = session.deadline, deadline > .now else {
            stopAudio()
            return
        }
        audioStop = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            guard let self else { return }
            self.stopAudio()
            // The audio playback keeps this process active while the timer is running.
            // Let the pending notification deliver and reconcile on the next foreground refresh.
        }
        guard player?.isPlaying != true else { return }
        do {
            if player == nil {
                if FileManager.default.fileExists(atPath: audioFile.path) {
                    player = try AVAudioPlayer(data: Data(contentsOf: audioFile))
                } else if let bundled = Bundle.main.url(forResource: "Rain", withExtension: "m4a") {
                    player = try AVAudioPlayer(contentsOf: bundled)
                }
            }
            guard let player else { return }
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, options: .mixWithOthers)
            try audio.setActive(true)
            player.volume = Float(data.preferences.volume)
            player.numberOfLoops = -1
            player.prepareToPlay()
            player.play()
        } catch {
            issue = "音频暂时无法播放。"
        }
    }

    private func stopAudio() {
        guard let player, player.isPlaying else { return }
        player.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func exportCSV() throws -> URL {
        let target = FileManager.default.temporaryDirectory.appending(path: "AppleTodo-\(UUID().uuidString).csv")
        let lines = data.history.sorted { $0.end < $1.end }.map { record in
            let escaped = record.title.replacingOccurrences(of: "\"", with: "\"\"")
            let prefix = ["=", "+", "-", "@", "\t", "\r"].contains(String(escaped.prefix(1))) ? "'" : ""
            return "\"\(prefix)\(escaped)\",\(record.end.ISO8601Format()),\(Int(record.seconds))"
        }
        try ("\u{FEFF}待办,结束时间,专注秒数\r\n" + lines.joined(separator: "\r\n")).write(to: target, atomically: true, encoding: .utf8)
        return target
    }
}
