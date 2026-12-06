import AVFoundation
import Combine
import CoreMedia
import CoreVideo
import Foundation

/// 裸镜全画面线性亮度积分测光引擎
/// 公式：R = (N^2 / (t * (ISO / 100))) * (MeanLinearLuma / 0.18)
/// 通过全画面像素线性亮度均值与硬件曝光参数联立，消除人脸自动曝光追踪与单点灯珠干扰
final class LuxMeterEngine: NSObject, ObservableObject {
    @Published private(set) var lux: Double = 0
    @Published private(set) var rawIndex: Double = 0
    @Published private(set) var history: [Double] = []
    @Published private(set) var minLux: Double?
    @Published private(set) var maxLux: Double?
    @Published private(set) var avgLux: Double?

    @Published private(set) var isOverexposed: Bool = false
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var permissionDenied: Bool = false
    @Published private(set) var errorMessage: String?

    @Published var isHolding: Bool = false
    @Published private(set) var cameraPosition: CameraPosition = .front

    let calibrationStore: CalibrationStore

    var captureSession: AVCaptureSession { session }

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.luxmeter.camera.session")
    private let outputQueue = DispatchQueue(label: "com.luxmeter.camera.output", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()

    // 仅在 outputQueue 中访问
    private var activeDevice: AVCaptureDevice?
    private var logSampleWindow: [Double] = []
    private let windowCapacity: Int = 18 // 约 0.6 秒采样窗口，覆盖多个 50Hz/100Hz 交流频闪周期
    private var smoothedLogRaw: Double?
    private var lastPublishTime: CFAbsoluteTime = 0
    private let publishInterval: CFAbsoluteTime = 0.45

    // 仅在 sessionQueue 中访问
    private var isConfigured = false

    // 仅在主线程中访问
    private let maxHistoryCount = 36
    private var sampleSum: Double = 0
    private var sampleCount: Int = 0

    init(calibrationStore: CalibrationStore = CalibrationStore()) {
        self.calibrationStore = calibrationStore
        super.init()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async { self.permissionDenied = false }
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.permissionDenied = !granted
                }
                if granted {
                    self.startSession()
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.permissionDenied = true
                self.isRunning = false
            }
        @unknown default:
            break
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
    }

    func toggleCamera() {
        let next = cameraPosition.toggled
        DispatchQueue.main.async {
            self.cameraPosition = next
            self.isHolding = false
            self.isOverexposed = false
            self.errorMessage = nil
            self.clearStatisticsOnMain()
        }
        outputQueue.async { [weak self] in
            self?.logSampleWindow.removeAll()
            self?.smoothedLogRaw = nil
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.configureInput(for: next)
            if !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async { self.isRunning = true }
            }
        }
    }

    func toggleHold() {
        DispatchQueue.main.async {
            self.isHolding.toggle()
        }
    }

    func resetStatistics() {
        DispatchQueue.main.async {
            self.clearStatisticsOnMain()
        }
    }

    /// 校准点变更后立即刷新当前读数并重置旧统计，避免校准前后的数值混算
    func refreshCalibratedDisplay() {
        DispatchQueue.main.async {
            self.clearStatisticsOnMain()
            guard self.rawIndex > 0 else { return }
            let updated = self.calibrationStore.calibratedLux(from: self.rawIndex, for: self.cameraPosition)
            self.lux = updated
            self.recordSampleOnMain(updated)
        }
    }

    // MARK: - Main-Thread Statistics

    private func clearStatisticsOnMain() {
        history.removeAll()
        minLux = nil
        maxLux = nil
        avgLux = nil
        sampleSum = 0
        sampleCount = 0
    }

    private func recordSampleOnMain(_ value: Double) {
        guard value.isFinite, value >= 0 else { return }
        history.append(value)
        if history.count > maxHistoryCount {
            history.removeFirst(history.count - maxHistoryCount)
        }
        sampleSum += value
        sampleCount += 1
        minLux = min(minLux ?? value, value)
        maxLux = max(maxLux ?? value, value)
        avgLux = sampleSum / Double(sampleCount)
    }

    // MARK: - Private Camera Setup

    private func startSession() {
        let position = cameraPosition
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession(for: position)
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = self.session.isRunning
            }
        }
    }

    private func configureSession(for position: CameraPosition) {
        session.beginConfiguration()
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        let device = attachDeviceInput(for: position)

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: outputQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

        session.commitConfiguration()
        if let device {
            configureHardwareForMetering(device)
        }
        isConfigured = (device != nil)
    }

    private func configureInput(for position: CameraPosition) {
        session.beginConfiguration()
        for existingInput in session.inputs {
            session.removeInput(existingInput)
        }
        let device = attachDeviceInput(for: position)
        session.commitConfiguration()
        if let device {
            configureHardwareForMetering(device)
        }
    }

    private func attachDeviceInput(for position: CameraPosition) -> AVCaptureDevice? {
        // 后置优先使用 120° 超广角物理镜头最大化采光视场；前置使用原生广角物理镜头，禁止虚拟多摄自动切换
        let device: AVCaptureDevice?
        if position == .back {
            device = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        } else {
            device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }

        guard let device else {
            DispatchQueue.main.async {
                self.errorMessage = "未找到可用的\(position.label)物理摄像头"
            }
            return nil
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                DispatchQueue.main.async {
                    self.errorMessage = "无法挂载\(position.label)摄像头输入"
                }
                return nil
            }
            session.addInput(input)
            outputQueue.async { [weak self] in
                self?.activeDevice = device
            }
            DispatchQueue.main.async {
                self.errorMessage = nil
            }
            return device
        } catch {
            DispatchQueue.main.async {
                self.errorMessage = "摄像头初始化失败：\(error.localizedDescription)"
            }
            return nil
        }
    }

    private func configureHardwareForMetering(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            // 保持 1.0x 满画幅最大视场，不锁定单点测光，让自动曝光全局平衡避免画面大片死白/死黑
            device.videoZoomFactor = 1.0
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.setExposureTargetBias(0, completionHandler: nil)

            if device.activeFormat.isVideoHDRSupported {
                device.automaticallyAdjustsVideoHDREnabled = false
                device.isVideoHDREnabled = false
            }
            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = false
            }
        } catch {
            DispatchQueue.main.async {
                self.errorMessage = "摄像头配置失败：\(error.localizedDescription)"
            }
        }
    }

    /// 对 Full-Range YUV 亮度平面均匀网格采样并反伽马还原为物理线性光强均值
    private func measureFrameLinearLuma(_ sampleBuffer: CMSampleBuffer) -> (meanLinear: Double, clippedRatio: Double)? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        guard width > 0, height > 0 else { return nil }

        let lumaBytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        let stepX = max(width / 32, 1)
        let stepY = max(height / 24, 1)

        var linearSum: Double = 0
        var clippedCount: Int = 0
        var totalSamples: Int = 0

        var y = stepY / 2
        while y < height {
            let rowOffset = y * bytesPerRow
            var x = stepX / 2
            while x < width {
                let pixel = lumaBytes[rowOffset + x]
                if pixel >= 252 {
                    clippedCount += 1
                }
                let normalized = Double(pixel) / 255.0
                linearSum += pow(normalized, 2.2)
                totalSamples += 1
                x += stepX
            }
            y += stepY
        }

        guard totalSamples > 0 else { return nil }
        return (linearSum / Double(totalSamples), Double(clippedCount) / Double(totalSamples))
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension LuxMeterEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let device = activeDevice else { return }

        let aperture = Double(device.lensAperture)
        let duration = CMTimeGetSeconds(device.exposureDuration)
        let iso = Double(device.iso)
        guard aperture > 0, duration > 0, duration.isFinite, iso > 0 else { return }

        guard let lumaStats = measureFrameLinearLuma(sampleBuffer) else { return }
        let clampedLinear = max(lumaStats.meanLinear, 0.002)

        // 全画面线性亮度均值与硬件物理曝光参数联立，自动抵消苹果自动曝光/人脸追踪引起的档位波动
        let instantRaw = (aperture * aperture) / (duration * (iso / 100.0)) * (clampedLinear / 0.18)
        guard instantRaw > 0, instantRaw.isFinite else { return }

        // 硬件饱和检测：快门与 ISO 均已贴近物理下限，且超过 85% 画面像素接近纯白
        let minDuration = CMTimeGetSeconds(device.activeFormat.minExposureDuration)
        let minISO = Double(device.activeFormat.minISO)
        let atFloor = (duration <= minDuration * 1.05) && (iso <= minISO * 1.05)
        let saturated = atFloor && (lumaStats.clippedRatio > 0.85)

        // 第一级：0.6 秒滑动窗口四分位截尾均值（IQM），剔除最高 25% 与最低 25% 的频闪/换档尖峰帧
        let instantLog = log(instantRaw)
        logSampleWindow.append(instantLog)
        if logSampleWindow.count > windowCapacity {
            logSampleWindow.removeFirst(logSampleWindow.count - windowCapacity)
        }

        let sortedWindow = logSampleWindow.sorted()
        let trimCount = sortedWindow.count / 4
        let coreSlice = sortedWindow[trimCount..<(sortedWindow.count - trimCount)]
        let iqmLog = coreSlice.reduce(0, +) / Double(max(coreSlice.count, 1))

        // 第二级：温和物理仪表阻尼
        let filteredLog: Double
        if let prevLog = smoothedLogRaw {
            filteredLog = prevLog + 0.35 * (iqmLog - prevLog)
        } else {
            filteredLog = iqmLog
        }
        smoothedLogRaw = filteredLog
        let smoothedRaw = exp(filteredLog)

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastPublishTime >= publishInterval else { return }
        lastPublishTime = now

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.rawIndex = smoothedRaw
            self.isOverexposed = saturated
            if !self.isHolding {
                let calibrated = self.calibrationStore.calibratedLux(from: smoothedRaw, for: self.cameraPosition)
                self.lux = calibrated
                self.recordSampleOnMain(calibrated)
            }
        }
    }
}
