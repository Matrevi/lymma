import CoreLocation
import Foundation
import HealthKit
import MotionKit

/// 跑步 / 步行：用手表 GPS 记录路线（地图上的位移），同时写入“健康”的训练路线。
/// 在主线程创建与回调。
final class LocationTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var startDate = Date()

    private(set) var points: [RoutePoint] = []
    private(set) var lastAccuracy: Double = -1
    /// 新的有效点（主线程回调）
    var onPoints: (([RoutePoint]) -> Void)?
    var onStatus: ((String) -> Void)?

    func start(healthStore: HKHealthStore, startDate: Date) {
        self.startDate = startDate
        points = []
        routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        manager.distanceFilter = kCLDistanceFilterNone
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        print("[LS-GPS] 开始定位，权限：\(statusText(manager.authorizationStatus))")
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.delegate = nil
    }

    /// 训练保存后，把路线挂到“健康”里的这次训练上。
    func attach(to workout: HKWorkout?) async {
        guard let workout, let routeBuilder, !points.isEmpty else { return }
        do {
            try await routeBuilder.finishRoute(with: workout, metadata: nil)
            print("[LS-GPS] 路线已写入健康：\(points.count) 个点")
        } catch {
            print("[LS-GPS] 路线写入健康失败：\(error.localizedDescription)")
        }
        self.routeBuilder = nil
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let good = locations.filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 50 && $0.timestamp >= startDate.addingTimeInterval(-5) }
        lastAccuracy = locations.last?.horizontalAccuracy ?? -1
        guard !good.isEmpty else { return }
        routeBuilder?.insertRouteData(good) { _, _ in }
        let pts = good.map {
            RoutePoint(t: $0.timestamp.timeIntervalSince(startDate), lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
                       alt: $0.altitude, hAcc: $0.horizontalAccuracy, speed: $0.speed, course: $0.course)
        }
        points += pts
        onPoints?(pts)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = statusText(manager.authorizationStatus)
        print("[LS-GPS] 定位权限：\(s)")
        onStatus?(s)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("[LS-GPS] 定位出错：\(error.localizedDescription)")
        onStatus?("定位出错")
    }

    private func statusText(_ s: CLAuthorizationStatus) -> String {
        switch s {
        case .authorizedAlways, .authorizedWhenInUse: return "已允许"
        case .denied: return "已拒绝（设置 → 隐私与安全性 → 定位服务 → LuckyStar）"
        case .restricted: return "受限"
        default: return "未决定"
        }
    }
}
