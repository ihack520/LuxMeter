import SwiftUI

struct CalibrationView: View {
    @ObservedObject var engine: LuxMeterEngine
    @ObservedObject var store: CalibrationStore
    @Environment(\.dismiss) private var dismiss

    @State private var referenceInput: String = ""
    @FocusState private var isInputFocused: Bool

    private var currentPoints: [CalibrationPoint] {
        store.points(for: engine.cameraPosition)
    }

    private var liveLux: Double {
        store.calibratedLux(from: engine.rawIndex, for: engine.cameraPosition)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("实时比对（\(engine.cameraPosition.label)摄像头）") {
                    HStack {
                        Text("当前读数")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(formattedLux(liveLux)) Lux")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                    }

                    HStack(spacing: 12) {
                        TextField("输入实体光度仪 Lux 值", text: $referenceInput)
                            .keyboardType(.decimalPad)
                            .focused($isInputFocused)

                        Button("记录点") {
                            recordCalibrationPoint()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canRecord)
                    }
                }

                Section("校准方法") {
                    Text("1. 将手机与实体光度仪并排水平放置（前置朝上或后置超广角对准光源），避免人头/手部遮挡镜头。\n2. 输入实体光度仪读数并点击「记录点」。在暗 / 中 / 亮 2~4 个不同亮度下各录 1 点，会自动进行平滑曲线拟合。\n3. 从贴白纸切换为裸镜（或反之）时，请先点下方「恢复未校准默认」再重新校准。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !currentPoints.isEmpty {
                    Section("已记录校准点（\(currentPoints.count)）") {
                        ForEach(currentPoints) { point in
                            HStack {
                                Text("\(formattedLux(point.referenceLux)) Lux")
                                    .font(.body)
                                    .monospacedDigit()
                                Spacer()
                                Text(String(format: "系数 %.2f", point.referenceLux / point.rawIndex))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete(perform: deletePoints)

                        Button("恢复未校准默认", role: .destructive) {
                            store.reset(for: engine.cameraPosition)
                            engine.refreshCalibratedDisplay()
                        }
                    }
                }
            }
            .navigationTitle("实体仪校准")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private var canRecord: Bool {
        guard engine.rawIndex > 0 else { return false }
        guard let value = parsedReferenceLux else { return false }
        return value > 0
    }

    private var parsedReferenceLux: Double? {
        let normalized = referenceInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private func recordCalibrationPoint() {
        guard let refLux = parsedReferenceLux, refLux > 0, engine.rawIndex > 0 else { return }
        store.addPoint(rawIndex: engine.rawIndex, referenceLux: refLux, for: engine.cameraPosition)
        engine.refreshCalibratedDisplay()
        referenceInput = ""
        isInputFocused = false
    }

    private func deletePoints(at offsets: IndexSet) {
        let idsToDelete = offsets.map { currentPoints[$0].id }
        for id in idsToDelete {
            store.removePoint(id: id, for: engine.cameraPosition)
        }
        engine.refreshCalibratedDisplay()
    }

    private func formattedLux(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0" }
        if value < 100 {
            return String(format: "%.1f", value)
        }
        return String(format: "%.0f", value)
    }
}
