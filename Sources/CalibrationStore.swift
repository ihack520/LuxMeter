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

/// 负责前/后摄像头独立的实体光度仪校准点存储与对数域最小二乘幂律拟合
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

    func addPoint(rawIndex: Double, referenceLux: Double, for position: CameraPosition) {
        guard rawIndex > 0, referenceLux > 0, rawIndex.isFinite, referenceLux.isFinite else { return }

        var list = points(for: position)
        list.append(CalibrationPoint(rawIndex: rawIndex, referenceLux: referenceLux))
        list.sort { $0.referenceLux < $1.referenceLux }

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
    /// - 0 个点：默认基准系数
    /// - 1 个点：单点精确比例缩放
    /// - >= 2 个点：对数域最小二乘拟合 ln(Lux) = gamma * ln(R) + b（斜率约束在物理合理区间 [0.85, 1.15]），
    ///   既能消除多点手抖误差与局部倒挂，又保证全量程绝对单调且外推稳定
    func calibratedLux(from rawIndex: Double, for position: CameraPosition) -> Double {
        guard rawIndex > 0, rawIndex.isFinite else { return 0 }
        let list = points(for: position)

        guard let first = list.first else {
            return rawIndex * Self.defaultConstant
        }

        if list.count == 1 {
            return rawIndex * (first.referenceLux / first.rawIndex)
        }

        let xs = list.map { log($0.rawIndex) }
        let ys = list.map { log($0.referenceLux) }
        let n = Double(list.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n

        var sxx: Double = 0
        var sxy: Double = 0
        for i in 0..<list.count {
            let dx = xs[i] - meanX
            sxx += dx * dx
            sxy += dx * (ys[i] - meanY)
        }

        // 若所有校准点集中在极窄亮度段，退化为几何平均比例系数（斜率 = 1.0）
        let gamma: Double
        if sxx > 0.05 {
            let rawSlope = sxy / sxx
            gamma = min(max(rawSlope, 0.85), 1.15)
        } else {
            gamma = 1.0
        }

        let intercept = meanY - gamma * meanX
        let result = exp(gamma * log(rawIndex) + intercept)
        return result.isFinite ? max(0, result) : 0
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
        return decoded.sorted { $0.referenceLux < $1.referenceLux }
    }

    private static func save(_ list: [CalibrationPoint], forKey key: String) {
        if let encoded = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }
}
