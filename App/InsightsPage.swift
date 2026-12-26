import Charts
import SwiftUI

struct InsightsPage: View {
    private struct Day: Identifiable {
        var date: Date
        var seconds: Double
        var id: Date { date }
    }
    private struct HourStat: Identifiable {
        var hour: Int
        var seconds: Double
        var id: Int { hour }
    }
    private struct MonthStat: Identifiable {
        var date: Date
        var seconds: Double
        var id: Date { date }
    }

    let store: FocusStore
    @State private var days = 7
    @State private var export: URL?
    @State private var exportFailed = false

    private var chartData: [Day] {
        let calendar = Calendar.current
        return (0..<days).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: .now),
                  let day = calendar.dateInterval(of: .day, for: date) else { return nil }
            return Day(date: day.start, seconds: store.data.seconds(in: day))
        }
    }

    private var hourData: [HourStat] {
        let calendar = Calendar.current
        let rangeStart = chartData.first?.date ?? .now
        let rangeEnd = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
        var buckets = Array(repeating: 0.0, count: 24)
        for record in store.data.history {
            for span in record.spans {
                var cursor = max(span.start, rangeStart)
                let limit = min(span.end, rangeEnd)
                while cursor < limit {
                    guard let hourInterval = calendar.dateInterval(of: .hour, for: cursor) else { break }
                    let end = min(hourInterval.end, limit)
                    let hour = calendar.component(.hour, from: cursor)
                    buckets[hour] += max(0, end.timeIntervalSince(cursor))
                    cursor = end
                }
            }
        }
        return buckets.enumerated().map { HourStat(hour: $0.offset, seconds: $0.element) }
    }

    private var monthData: [MonthStat] {
        let calendar = Calendar.current
        return (0..<12).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: .now),
                  let interval = calendar.dateInterval(of: .month, for: date) else { return nil }
            return MonthStat(date: interval.start, seconds: store.data.seconds(in: interval))
        }
    }

    var body: some View {
        let chart = chartData
        let total = chart.reduce(0) { $0 + $1.seconds }
        let from = chart.first?.date ?? .now
        ScrollView {
            VStack(spacing: 18) {
                Panel {
                    Picker("统计区间", selection: $days) {
                        Text("周").tag(7)
                        Text("月").tag(30)
                        Text("年").tag(365)
                    }
                    .pickerStyle(.segmented)
                    Text(minutesLabel(total))
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    Text(days == 7 ? "本周专注" : days == 30 ? "本月专注" : "年度专注").font(.subheadline).foregroundStyle(.secondary)
                    Chart(chart) { day in
                        BarMark(x: .value("Date", day.date, unit: .day), y: .value("Minutes", day.seconds / 60))
                            .foregroundStyle(Color.orchard.gradient)
                            .accessibilityLabel(day.date.formatted(date: .abbreviated, time: .omitted))
                            .accessibilityValue(minutesLabel(day.seconds))
                    }
                    .chartYAxisLabel("Minutes")
                    .frame(height: 220)
                }
                Panel {
                    Text("累计专注与习惯") .font(.headline)
                    let lifetime = store.data.history.reduce(0) { $0 + $1.seconds }
                    let daily = chart.filter { $0.seconds > 0 }.count
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 22) { metrics(lifetime: lifetime, daily: daily) }
                        VStack(alignment: .leading) { metrics(lifetime: lifetime, daily: daily) }
                    }
                }
                Panel {
                    HStack {
                        Text("专注时段分布").font(.headline)
                        Spacer()
                        Text("24 小时").font(.caption).foregroundStyle(.secondary)
                    }
                    Chart(hourData) { item in
                        BarMark(x: .value("Hour", item.hour), y: .value("Minutes", item.seconds / 60))
                            .foregroundStyle(Color.orchard.gradient)
                            .cornerRadius(5)
                    }
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                            AxisValueLabel { if let hour = value.as(Int.self) { Text("\(hour)时") } }
                        }
                    }
                    .chartYAxisLabel("Minutes")
                    .frame(height: 190)
                }
                Panel {
                    Text("年度数据 · 最近 12 个月").font(.headline)
                    Chart(monthData) { item in
                        LineMark(x: .value("Month", item.date, unit: .month), y: .value("Minutes", item.seconds / 60))
                            .foregroundStyle(Color.orchard)
                            .interpolationMethod(.catmullRom)
                        AreaMark(x: .value("Month", item.date, unit: .month), y: .value("Minutes", item.seconds / 60))
                            .foregroundStyle(Color.orchard.opacity(0.12))
                            .interpolationMethod(.catmullRom)
                    }
                    .chartYAxisLabel("Minutes")
                    .frame(height: 190)
                }
                Panel {
                    Text("专注记录").font(.headline)
                    let records = store.data.history.filter { $0.end >= from }.sorted { $0.end > $1.end }
                    if records.isEmpty {
                        Text("结束一轮专注后，记录会显示在这里。").foregroundStyle(.secondary)
                    }
                    ForEach(records.prefix(100)) { item in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                Text(item.end.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(minutesLabel(item.seconds)).font(.subheadline)
                        }
                        if item.id != records.prefix(100).last?.id { Divider() }
                    }
                    if records.count > 100 {
                        Text("显示最新 100 条。CSV 包含全部记录。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("生成 CSV", systemImage: "square.and.arrow.up") {
                        do { export = try store.exportCSV() } catch { exportFailed = true }
                    }
                    if let export { ShareLink(item: export) { Label("分享 CSV", systemImage: "arrow.up.doc") } }
                }
            }
            .frame(maxWidth: 900)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .background(Color.workspaceBackground)
        .navigationTitle("统计")
        .alert("无法导出专注记录", isPresented: $exportFailed) {
            Button("关闭", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func metrics(lifetime: Double, daily: Int) -> some View {
        Label(minutesLabel(lifetime), systemImage: "hourglass")
        Label("区间内专注 \(daily) 天", systemImage: "calendar")
        Label("共 \(store.data.history.count) 次", systemImage: "flame")
    }
}
