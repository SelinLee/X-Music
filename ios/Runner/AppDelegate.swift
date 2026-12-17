import AVFoundation
import Accelerate
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    HighlightChannel.register(engineBridge.applicationRegistrar.messenger())
  }
}

private final class HighlightChannel {
  private final class SpectrumResult { var values: [Float]? }
  private let queue = OperationQueue()

  static func register(_ messenger: FlutterBinaryMessenger) {
    let handler = HighlightChannel()
    handler.queue.maxConcurrentOperationCount = 1
    handler.queue.qualityOfService = .utility
    FlutterMethodChannel(name: "x_music/highlights", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        handler.queue.cancelAllOperations()
        if call.method == "cancel" {
          result(nil)
          return
        }
        guard call.method == "spectrum", let path = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        let task = BlockOperation()
        let output = SpectrumResult()
        task.addExecutionBlock { [weak task] in
          output.values = try? measure(path) { task?.isCancelled != false }
        }
        task.completionBlock = {
          let values = output.values
          DispatchQueue.main.async {
            result(values.map { floats in
              floats.withUnsafeBytes { FlutterStandardTypedData(float32: Data($0)) }
            })
          }
        }
        handler.queue.addOperation(task)
      }
  }

  private static func measure(_ path: String, cancelled: () -> Bool) throws -> [Float]? {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let format = file.processingFormat
    let rate = Int(format.sampleRate)
    guard (12000...384000).contains(rate), format.channelCount > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: format,
              frameCapacity: AVAudioFrameCount((rate + 3) / 4)) else { return nil }
    let step = rate / 12000
    let window = (0..<2048).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / 2047) }
    let coefficients: [Double] = (0..<60).map { k in
      let frequency = 440.0 * pow(2.0, Double(k - 21) / 12.0)
      return 2 * cos(2 * Double.pi * frequency * Double(step) / Double(rate))
    }
    var signal = [Double](repeating: 0, count: 2048)
    var output = [Float]()
    for frame in 0...4800 {
      if cancelled() { return nil }
      let count = (frame + 1) * rate / 4 - frame * rate / 4
      try file.read(into: buffer, frameCount: AVAudioFrameCount(count))
      if Int(buffer.frameLength) < count { return output }
      guard let channels = buffer.floatChannelData else { return nil }
      var sum: Float = 0
      var strongest: Float = -1
      var channel = 0
      for c in 0..<Int(format.channelCount) {
        var mean: Float = 0
        vDSP_measqv(channels[c], 1, &mean, vDSP_Length(count))
        sum += mean
        if mean > strongest {
          strongest = mean
          channel = c
        }
      }
      output.append(sum / Float(format.channelCount))
      // 与 Android 一致：中心采样、Hann 窗、半音频率 Goertzel。
      var pos = (count - step * 2048) / 2
      for i in signal.indices {
        var sample = 0.0
        for _ in 0..<step {
          sample += Double(channels[channel][pos])
          pos += 1
        }
        signal[i] = window[i] * sample / Double(step)
      }
      for coefficient in coefficients {
        var a = 0.0
        var b = 0.0
        for value in signal {
          let next = value + coefficient * a - b
          b = a
          a = next
        }
        let power = a * a + b * b - coefficient * a * b
        output.append(Float(sqrt(max(0, power)) / 1024))
      }
    }
    return nil
  }
}
