import Combine
import Foundation

enum CameraPosition: String, Codable, CaseIterable {
    case front
    case back

    var label: String {
        switch self {
        case .front: return "前置"
        case .back: return "后置"
        }
    }

    var toggled: CameraPosition {
        self == .front ? .back : .front
    }
}

struct CalibrationPoint: Codable, Identifiable, Equatable {
    let id: UUID
    let rawIndex: Double
    let referenceLux: Double

    init(id: UUID = UUID(), rawIndex: Double, referenceLux: Double) {
        self.id = id
        self.rawIndex = rawIndex
        self.referenceLux = referenceLux
    }
}

/// 负责前/后摄像头独立的实体光度仪校准点存储与对数域分段插值换算
final class CalibrationStore: ObservableObject {
    /// 未校准时的 ISO 2720 经验基准系数 (Lux ≈ C * R)
    static let defaultConstant: Double = 2.5

    @Published private(set) var frontPoints: [CalibrationPoint] = []
    @Published private(set) var backPoints: [CalibrationPoint] = []

    private let frontKey = "luxmeter.calibration.front.v1"
    private let backKey = "luxmeter.calibration.back.v1"

    init() {
        frontPoints = Self.load(forKey: frontKey)
        backPoints = Self.load(forKey: backKey)
    }

    func points(for position: CameraPosition) -> [CalibrationPoint] {
        switch position {
        case .front: return frontPoints
        case .back: return backPoints
        }
    }

    /// 新增校准点；若与现有点原始曝光指数差距 < 8%，则覆盖旧点以避免近距两点产生异常斜率
    func addPoint(rawIndex: Double, referenceLux: Double, for position: CameraPosition) {
        guard rawIndex > 0, referenceLux > 0, rawIndex.isFinite, referenceLux.isFinite else { return }

        var list = points(for: position)
        list.removeAll { existing in
            abs(log(existing.rawIndex) - log(rawIndex)) < 0.08
        }
        list.append(CalibrationPoint(rawIndex: rawIndex, referenceLux: referenceLux))
        list.sort { $0.rawIndex < $1.rawIndex }

        update(list, for: position)
    }

    func removePoint(id: UUID, for position: CameraPosition) {
        var list = points(for: position)
        list.removeAll { $0.id == id }
        update(list, for: position)
    }

    func reset(for position: CameraPosition) {
        update([], for: position)
    }

    /// 将相机实时光学指数 rawIndex 换算为校准后的 Lux
    /// - 0 个点：使用默认线性基准常数
    /// - 1 个点：按单点比例线性缩放
    /// - >= 2 个点：在 log(R)-log(Lux) 对数域分段线性插值；超出首尾校准范围时按物理线性斜率(1.0)外推防止发散
    func calibratedLux(from rawIndex: Double, for position: CameraPosition) -> Double {
        guard rawIndex > 0, rawIndex.isFinite else { return 0 }
        let sorted = points(for: position)

        guard let first = sorted.first else {
            return rawIndex * Self.defaultConstant
        }

        if sorted.count == 1 {
            return rawIndex * (first.referenceLux / first.rawIndex)
        }

        if rawIndex <= first.rawIndex {
            return first.referenceLux * (rawIndex / first.rawIndex)
        }

        if let last = sorted.last, rawIndex >= last.rawIndex {
            return last.referenceLux * (rawIndex / last.rawIndex)
        }

        let targetLogR = log(rawIndex)
        for idx in 0..<(sorted.count - 1) {
            let p0 = sorted[idx]
            let p1 = sorted[idx + 1]
            if rawIndex >= p0.rawIndex && rawIndex <= p1.rawIndex {
                let x0 = log(p0.rawIndex)
                let x1 = log(p1.rawIndex)
                let y0 = log(p0.referenceLux)
                let y1 = log(p1.referenceLux)
                let dx = x1 - x0
                guard dx > 1e-9 else {
                    return p0.referenceLux * (rawIndex / p0.rawIndex)
                }
                let t = (targetLogR - x0) / dx
                let interpolatedLogLux = y0 + t * (y1 - y0)
                return exp(interpolatedLogLux)
            }
        }

        return rawIndex * Self.defaultConstant
    }

    private func update(_ list: [CalibrationPoint], for position: CameraPosition) {
        switch position {
        case .front:
            frontPoints = list
            Self.save(list, forKey: frontKey)
        case .back:
            backPoints = list
            Self.save(list, forKey: backKey)
        }
    }

    private static func load(forKey key: String) -> [CalibrationPoint] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([CalibrationPoint].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.rawIndex < $1.rawIndex }
    }

    private static func save(_ list: [CalibrationPoint], forKey key: String) {
        if let encoded = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }
}
