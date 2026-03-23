import Foundation
import HealthKit

@MainActor
class HealthKitManager: ObservableObject {
    
    private let healthStore = HKHealthStore()
    
    @Published var currentHeartRate: Double = 0
    @Published var todaySteps: Int = 0
    @Published var isAuthorized = false
    
    private var heartRateQuery: HKObserverQuery?
    
    // MARK: - Authorization
    
    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        
        let readTypes: Set<HKObjectType> = [
            HKQuantityType(.heartRate),
            HKQuantityType(.stepCount)
        ]
        
        healthStore.requestAuthorization(toShare: [], read: readTypes) { [weak self] success, error in
            Task { @MainActor in
                self?.isAuthorized = success
                if success {
                    self?.startHeartRateObserver()
                    self?.fetchTodaySteps()
                }
                if let error { print("HealthKit auth error: \(error)") }
            }
        }
    }
    
    // MARK: - Heart Rate (latest sample)
    
    func fetchLatestHeartRate() {
        let heartRateType = HKQuantityType(.heartRate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        let query = HKSampleQuery(
            sampleType: heartRateType,
            predicate: nil,
            limit: 1,
            sortDescriptors: [sortDescriptor]
        ) { [weak self] _, samples, error in
            guard let sample = samples?.first as? HKQuantitySample else { return }
            let bpm = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            Task { @MainActor in
                self?.currentHeartRate = bpm
            }
        }
        healthStore.execute(query)
    }
    
    private func startHeartRateObserver() {
        let heartRateType = HKQuantityType(.heartRate)
        
        heartRateQuery = HKObserverQuery(sampleType: heartRateType, predicate: nil) { [weak self] _, completionHandler, error in
            if error == nil {
                self?.fetchLatestHeartRate()
            }
            completionHandler()
        }
        
        if let query = heartRateQuery {
            healthStore.execute(query)
        }
        
        // Initial fetch
        fetchLatestHeartRate()
    }
    
    // MARK: - Steps (today cumulative)
    
    func fetchTodaySteps() {
        let stepsType = HKQuantityType(.stepCount)
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: now, options: .strictStartDate)
        
        let query = HKStatisticsQuery(
            quantityType: stepsType,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum
        ) { [weak self] _, result, error in
            guard let sum = result?.sumQuantity() else { return }
            let steps = Int(sum.doubleValue(for: .count()))
            Task { @MainActor in
                self?.todaySteps = steps
            }
        }
        healthStore.execute(query)
    }
}
