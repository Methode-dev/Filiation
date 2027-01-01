import AVFoundation
import Accelerate
import FlutterMacOS

/// Écrit un MP4 (H.264) image par image, avec l'encodeur de macOS.
final class VideoEncoder {
  enum Failure: Error { case message(String) }

  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var width = 0, height = 0, fps: Int32 = 30, count: Int64 = 0

  func start(path: String, width: Int, height: Int, fps: Int) throws {
    cancel()
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: width * height * fps / 6,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      ],
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
    ])
    guard writer.canAdd(input) else { throw Failure.message("H.264") }
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Failure.message("AVAssetWriter") }
    writer.startSession(atSourceTime: .zero)
    (self.writer, self.input, self.adaptor) = (writer, input, adaptor)
    (self.width, self.height, self.fps, self.count) = (width, height, Int32(fps), 0)
  }

  /// [rgba] : une image, ligne par ligne, de haut en bas.
  func add(_ rgba: Data) throws {
    guard let writer = writer, let input = input, let adaptor = adaptor, let pool = adaptor.pixelBufferPool else { throw Failure.message("closed") }
    guard rgba.count == width * height * 4 else { throw Failure.message("size") }
    while !input.isReadyForMoreMediaData {
      if writer.status != .writing { throw writer.error ?? Failure.message("AVAssetWriter") }
      Thread.sleep(forTimeInterval: 0.002)
    }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made else { throw Failure.message("CVPixelBuffer") }
    CVPixelBufferLockBaseAddress(buffer, [])
    rgba.withUnsafeBytes { raw in
      var from = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress!), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
      var to = vImage_Buffer(data: CVPixelBufferGetBaseAddress(buffer), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      vImagePermuteChannels_ARGB8888(&from, &to, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard adaptor.append(buffer, withPresentationTime: CMTime(value: count, timescale: fps)) else { throw writer.error ?? Failure.message("append") }
    count += 1
  }

  func finish() throws {
    guard let writer = writer, let input = input else { throw Failure.message("closed") }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: count, timescale: fps))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    defer { clear() }
    if writer.status != .completed { throw writer.error ?? Failure.message("AVAssetWriter") }
  }

  func cancel() {
    if writer?.status == .writing { writer?.cancelWriting() }
    clear()
  }

  private func clear() { (writer, input, adaptor) = (nil, nil, nil) }
}

/// Relie l'encodeur à Dart, sans bloquer la fenêtre.
final class VideoChannel {
  private let encoder = VideoEncoder()
  private let queue = DispatchQueue(label: "filiation.video")

  static func register(_ messenger: FlutterBinaryMessenger) {
    let own = VideoChannel()
    FlutterMethodChannel(name: "filiation/video", binaryMessenger: messenger).setMethodCallHandler { own.handle($0, $1) }
  }

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    queue.async {
      var answer: Any?
      do {
        switch call.method {
        case "start":
          guard let a = call.arguments as? [String: Any], let path = a["path"] as? String, let w = a["width"] as? Int, let h = a["height"] as? Int, let fps = a["fps"] as? Int else { throw VideoEncoder.Failure.message("arguments") }
          try self.encoder.start(path: path, width: w, height: h, fps: fps)
        case "frame":
          guard let d = call.arguments as? FlutterStandardTypedData else { throw VideoEncoder.Failure.message("arguments") }
          try self.encoder.add(d.data)
        case "finish": try self.encoder.finish()
        case "cancel": self.encoder.cancel()
        default: answer = FlutterMethodNotImplemented
        }
      } catch VideoEncoder.Failure.message(let m) {
        answer = FlutterError(code: "video", message: m, details: nil)
      } catch {
        answer = FlutterError(code: "video", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }
}
