import Foundation
import HealthKit

struct HourBucket: Identifiable {
    let id = UUID()
    let hour: Int
    let steps: Int
}

@MainActor
final class HealthManager: ObservableObject {
    private let store = HKHealthStore()

    @Published var authorized = false
    @Published var todaySteps: Int = 0
    @Published var ownStepsToday: Int = 0
    @Published var isWorking = false
    @Published var statusMessage: String? = nil

    private var stepType: HKQuantityType { HKQuantityType(.stepCount) }
    private var distanceType: HKQuantityType { HKQuantityType(.distanceWalkingRunning) }
    private var energyType: HKQuantityType { HKQuantityType(.activeEnergyBurned) }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async {
        guard isAvailable else {
            statusMessage = "此设备不支持健康数据"
            return
        }
        let share: Set<HKSampleType> = [stepType, distanceType, energyType]
        let read: Set<HKObjectType> = [stepType, distanceType, energyType]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            authorized = true
            await refresh()
        } catch {
            statusMessage = "授权失败：\(error.localizedDescription)"
        }
    }

    func refresh() async {
        todaySteps = await fetchTodayTotal()
        ownStepsToday = await fetchOwnToday()
    }

    private func todayPredicate() -> NSPredicate {
        let start = Calendar.current.startOfDay(for: Date())
        return HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
    }

    private func fetchTodayTotal() async -> Int {
        await withCheckedContinuation { cont in
            let query = HKStatisticsQuery(
                quantityType: stepType,
                quantitySamplePredicate: todayPredicate(),
                options: .cumulativeSum
            ) { _, stats, _ in
                let value = stats?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                cont.resume(returning: Int(value.rounded()))
            }
            store.execute(query)
        }
    }

    private func fetchOwnToday() async -> Int {
        let source = HKSource.default()
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            todayPredicate(),
            HKQuery.predicateForObjects(from: source)
        ])
        return await withCheckedContinuation { cont in
            let query = HKStatisticsQuery(
                quantityType: stepType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, stats, _ in
                let value = stats?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                cont.resume(returning: Int(value.rounded()))
            }
            store.execute(query)
        }
    }

    /// Hour-of-day activity weights, shaped like a normal day:
    /// morning commute, midday bump, evening peak.
    private func hourWeight(_ hour: Int) -> Double {
        switch hour {
        case 0...5: return 0.02
        case 6: return 0.5
        case 7: return 1.4
        case 8: return 1.8
        case 9: return 1.0
        case 10: return 0.8
        case 11: return 0.9
        case 12: return 1.5
        case 13: return 1.1
        case 14: return 0.8
        case 15: return 0.8
        case 16: return 0.9
        case 17: return 1.3
        case 18: return 1.9
        case 19: return 2.0
        case 20: return 1.6
        case 21: return 1.0
        case 22: return 0.5
        default: return 0.2
        }
    }

    /// Split `total` steps across the elapsed hours of today.
    func plan(total: Int, now: Date = Date()) -> [HourBucket] {
        guard total > 0 else { return [] }
        let cal = Calendar.current
        let currentHour = cal.component(.hour, from: now)
        let startHour = currentHour < 7 ? 0 : 6
        let hours = Array(startHour...currentHour)
        let weights = hours.map { h -> Double in
            var w = hourWeight(h)
            if h == currentHour {
                // Only the elapsed fraction of the current hour.
                let minute = cal.component(.minute, from: now)
                w *= max(0.15, Double(minute) / 60.0)
            }
            // Deterministic-ish jitter so the curve is not perfectly smooth.
            w *= 0.82 + Double((h * 37 + total) % 41) / 100.0
            return w
        }
        let weightSum = weights.reduce(0, +)
        guard weightSum > 0 else { return [] }

        var buckets: [HourBucket] = []
        var assigned = 0
        for (index, hour) in hours.enumerated() {
            var steps: Int
            if index == hours.count - 1 {
                steps = total - assigned
            } else {
                steps = Int((Double(total) * weights[index] / weightSum).rounded())
                steps = min(steps, 6500)
            }
            steps = max(0, steps)
            assigned += steps
            if steps > 0 {
                buckets.append(HourBucket(hour: hour, steps: steps))
            }
        }
        return buckets
    }

    func write(total: Int) async -> Bool {
        guard total > 0, !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }

        let cal = Calendar.current
        let now = Date()
        let startOfDay = cal.startOfDay(for: now)
        let buckets = plan(total: total, now: now)
        var samples: [HKSample] = []

        for bucket in buckets {
            // Split each hour into 5-15 minute chunks (<= ~1200 steps each),
            // cadence 90-110 steps/min, small gaps between chunks,
            // never overlapping, never in the future.
            var remaining = bucket.steps
            var chunkIndex = 0
            var cursor = cal.date(byAdding: .hour, value: bucket.hour, to: startOfDay) ?? startOfDay
            cursor = cursor.addingTimeInterval(Double((bucket.hour * 7919 + bucket.steps) % 600))
            while remaining > 0 {
                let chunkSteps = min(remaining, 700 + (bucket.hour * 31 + chunkIndex * 173) % 500)
                let cadence = 90.0 + Double((bucket.hour * 13 + chunkIndex * 7) % 21)
                let duration = Double(chunkSteps) / cadence * 60.0
                var start = cursor
                var end = start.addingTimeInterval(duration)
                if end > now {
                    end = now
                    start = end.addingTimeInterval(-duration)
                }
                if start < startOfDay { start = startOfDay }
                guard end > start else { break }

                samples.append(HKQuantitySample(
                    type: stepType,
                    quantity: HKQuantity(unit: .count(), doubleValue: Double(chunkSteps)),
                    start: start, end: end
                ))
                samples.append(HKQuantitySample(
                    type: distanceType,
                    quantity: HKQuantity(unit: .meter(), doubleValue: Double(chunkSteps) * 0.72),
                    start: start, end: end
                ))
                samples.append(HKQuantitySample(
                    type: energyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(chunkSteps) * 0.04),
                    start: start, end: end
                ))
                remaining -= chunkSteps
                chunkIndex += 1
                // 3-9 minute rest between chunks.
                cursor = end.addingTimeInterval(Double(180 + (chunkIndex * 137) % 360))
                if cursor >= now { break }
            }
        }

        do {
            try await store.save(samples)
            statusMessage = "已写入 \(total.formatted()) 步"
            await refresh()
            return true
        } catch {
            statusMessage = "写入失败：\(error.localizedDescription)"
            return false
        }
    }

    func deleteOwnToday() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let source = HKSource.default()
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            todayPredicate(),
            HKQuery.predicateForObjects(from: source)
        ])
        do {
            for type in [stepType, distanceType, energyType] {
                _ = try await store.deleteObjects(of: type, predicate: predicate)
            }
            statusMessage = "已删除本 App 今日写入的数据"
            await refresh()
        } catch {
            statusMessage = "删除失败：\(error.localizedDescription)"
        }
    }
}
