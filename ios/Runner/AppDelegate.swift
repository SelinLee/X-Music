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
  private final class EnergyResult { var values: [Double]? }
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
        guard call.method == "energy", let path = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        let task = BlockOperation()
        let output = EnergyResult()
        task.addExecutionBlock { [weak task] in
          output.values = try? measure(path) { task?.isCancelled != false }
        }
        task.completionBlock = {
          let values = output.values
          DispatchQueue.main.async { result(values) }
        }
        handler.queue.addOperation(task)
      }
  }

  private static func measure(_ path: String, cancelled: () -> Bool) throws -> [Double]? {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let format = file.processingFormat
    let frames = AVAudioFrameCount(format.sampleRate)
    guard frames > 0, frames <= 384000, format.channelCount > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
    var power = [Double]()
    while !cancelled() && power.count <= 1200 {
      try file.read(into: buffer, frameCount: frames)
      if buffer.frameLength < frames { return power }
      guard let channels = buffer.floatChannelData else { return nil }
      var sum: Float = 0
      for c in 0..<Int(format.channelCount) {
        var mean: Float = 0
        vDSP_measqv(channels[c], 1, &mean, vDSP_Length(frames))
        sum += mean
      }
      power.append(Double(sum) / Double(format.channelCount))
    }
    return nil
  }
}
