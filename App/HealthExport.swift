#if APPLETODO_HEALTHKIT
import HealthKit
import SwiftUI

struct HealthExport: View {
    let records: [FocusRecord]
    @State private var exporting = false
    @State private var result: String?

    var body: some View {
        Section("Apple 健康") {
            Button("写入正念训练", systemImage: "heart.text.clipboard") {
                exporting = true
                Task {
                    defer { exporting = false }
                    do {
                        try await writeMindfulMinutes()
                        result = "已向 Apple 健康写入专注时段。"
                    } catch {
                        result = "无法写入。请检查 Apple 健康授权与设备设置。"
                    }
                }
            }
            .disabled(records.isEmpty || exporting || !HKHealthStore.isHealthDataAvailable())
            if let result { Text(result).font(.footnote) }
        }
    }

    private func writeMindfulMinutes() async throws {
        let store = HKHealthStore()
        let type = HKCategoryType(.mindfulSession)
        try await store.requestAuthorization(toShare: [type], read: [])
        guard store.authorizationStatus(for: type) == .sharingAuthorized else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let samples: [HKObject] = records.flatMap { record in
            record.spans.enumerated().map { index, span in
                HKCategorySample(type: type, value: HKCategoryValue.notApplicable.rawValue,
                                 start: span.start, end: span.end,
                                 metadata: [HKMetadataKeySyncIdentifier: "\(record.id.uuidString)-\(index)",
                                            HKMetadataKeySyncVersion: NSNumber(value: 1)])
            }
        }
        if !samples.isEmpty { try await store.save(samples) }
    }
}
#endif
