import AVFoundation
import SwiftUI
import UIKit

struct ContentView: View {
    @ObservedObject var engine: LuxMeterEngine
    @ObservedObject var store: CalibrationStore
    @State private var showCalibration = false

    private let accentGreen = Color(red: 0.255, green: 0.616, blue: 0.286)
    private let accentBlue = Color(red: 0.180, green: 0.392, blue: 0.898)
    private let textPrimary = Color(red: 0.082, green: 0.114, blue: 0.173)
    private let textSecondary = Color(red: 0.416, green: 0.455, blue: 0.525)
    private let surfaceGray = Color(red: 0.957, green: 0.965, blue: 0.976)

    private var calibrationCount: Int {
        store.points(for: engine.cameraPosition).count
    }

    private var statusText: String {
        if engine.isOverexposed {
            return "超出量程 · 建议加白纸漫射罩"
        }
        if engine.isHolding {
            return "已锁定当前数值"
        }
        return calibrationCount > 0 ? "实时照度 · 已校准(\(calibrationCount)点)" : "实时照度估算"
    }

    private var statusColor: Color {
        if engine.isOverexposed {
            return .orange
        }
        if engine.isHolding {
            return accentBlue
        }
        return accentGreen
    }

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            if engine.permissionDenied {
                permissionView
            } else {
                mainContent
            }
        }
        .sheet(isPresented: $showCalibration) {
            CalibrationView(engine: engine, store: store)
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            // 顶部栏：Lux Meter + 校准齿轮
            HStack {
                Text("Lux Meter")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(textPrimary)

                Spacer()

                Button {
                    showCalibration = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(textSecondary)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)

            Spacer(minLength: 8)

            // 核心光度读数区
            VStack(spacing: 4) {
                Image(systemName: "sun.max")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(engine.isOverexposed ? .orange : accentGreen)
                    .padding(.bottom, 2)

                Text(formattedLux(engine.lux))
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)

                Text("Lux · 勒克斯")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(textSecondary)

                Text(statusText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(statusColor)
                    .padding(.top, 2)

                if let error = engine.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }

            Spacer(minLength: 12)

            // 摄像头实时取景预览（直观确认测光视野与遮挡情况）
            CameraPreviewView(session: engine.captureSession)
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.black.opacity(0.06), lineWidth: 1)
                )
                .padding(.bottom, 14)

            // 实时光度波形图
            LuxSparklineChart(values: engine.history, lineColor: accentGreen)
                .frame(height: 82)
                .padding(.bottom, 16)

            // 最小值 / 平均值 / 最大值（轻点统计区可重置）
            HStack(spacing: 12) {
                statCard(title: "最小值", value: engine.minLux)
                statCard(title: "平均值", value: engine.avgLux)
                statCard(title: "最大值", value: engine.maxLux)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                engine.resetStatistics()
            }
            .padding(.bottom, 14)

            // 切换前后摄像头条形按钮
            Button {
                engine.toggleCamera()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(textPrimary)

                    Text("切换前后摄像头")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(textPrimary)

                    Spacer()

                    Text(engine.cameraPosition.label)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(textSecondary)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(surfaceGray, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)

            // 底部蓝色主按钮：锁定 / 解除锁定
            Button {
                engine.toggleHold()
            } label: {
                Text(engine.isHolding ? "解除当前数值锁定" : "锁定当前数值")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        engine.isHolding ? textPrimary : accentBlue,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 24)
    }

    private func statCard(title: String, value: Double?) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(textSecondary)

            Text(value.map(formattedLux) ?? "--")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(surfaceGray, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 36))
                .foregroundStyle(textSecondary)

            Text("需要摄像头权限")
                .font(.title3.weight(.semibold))
                .foregroundStyle(textPrimary)

            Text("用于实时采集曝光参数计算环境光度（Lux），不会拍摄或存储任何画面。")
                .font(.footnote)
                .foregroundStyle(textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            Button("前往系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(accentBlue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.top, 4)
        }
    }

    private func formattedLux(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0" }
        if value < 100 {
            return String(format: "%.1f", value)
        }
        return String(format: "%.0f", value)
    }
}

/// 硬件零拷贝实时摄像头取景框
private struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        updateRotation(for: view.previewLayer)
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        updateRotation(for: uiView.previewLayer)
    }

    private func updateRotation(for layer: AVCaptureVideoPreviewLayer) {
        if let connection = layer.connection, connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }
}

/// 轻量原生实时光度折线面积图（虚线参考网格 + 柔和渐变填充）
private struct LuxSparklineChart: View {
    let values: [Double]
    let lineColor: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let gridColor = Color(red: 0.878, green: 0.902, blue: 0.929)

            ZStack {
                // 两条水平浅灰虚线参考线
                Path { path in
                    for ratio in [0.12, 0.50] {
                        let y = height * ratio
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                }
                .stroke(gridColor, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                if values.count >= 2 {
                    let points = normalizedPoints(width: width, height: height)

                    // 折线下方淡绿色渐变填充
                    Path { path in
                        guard let first = points.first, let last = points.last else { return }
                        path.move(to: CGPoint(x: first.x, y: height))
                        path.addLine(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                        path.addLine(to: CGPoint(x: last.x, y: height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [lineColor.opacity(0.16), lineColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // 绿色折线本体
                    Path { path in
                        guard let first = points.first else { return }
                        path.move(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(
                        lineColor,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
    }

    private func normalizedPoints(width: CGFloat, height: CGFloat) -> [CGPoint] {
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let span = max(maxVal - minVal, max(maxVal * 0.15, 1.0))
        let lowerBound = max(0, minVal - span * 0.20)
        let upperBound = maxVal + span * 0.20
        let effectiveRange = max(upperBound - lowerBound, 1.0)

        let topPad: CGFloat = 10
        let bottomPad: CGFloat = 8
        let usableHeight = max(height - topPad - bottomPad, 1)
        let stepX = width / CGFloat(max(values.count - 1, 1))

        return values.enumerated().map { idx, val in
            let x = CGFloat(idx) * stepX
            let normalized = (val - lowerBound) / effectiveRange
            let clamped = min(max(normalized, 0), 1)
            let y = topPad + usableHeight * (1 - CGFloat(clamped))
            return CGPoint(x: x, y: y)
        }
    }
}
