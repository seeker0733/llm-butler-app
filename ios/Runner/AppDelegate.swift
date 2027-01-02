import Flutter
import UIKit

/// iOS 网络桥接：使用系统 URLSession 访问自有主机。
///
/// 背景：`dart:io` 在 iOS 上直接使用 BSD socket，在「本地网络隐私」授权下
/// 可能返回 errno 65（No route to host），而同一台设备的 Safari / URLSession
/// 可以正常访问同一局域网地址。改走 URLSession 与系统网络栈一致，
/// 并把原生错误域与错误码透出以便定位。
final class NativeNetBridge: NSObject, FlutterStreamHandler, URLSessionDataDelegate {
  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var sink: FlutterEventSink?
  private var dataTask: URLSessionDataTask?
  private var session: URLSession?
  private var buffer = ""
  private var statusCode = 0
  private var errorBody = ""

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(name: "dev.llmbutler/net", binaryMessenger: messenger)
    eventChannel = FlutterEventChannel(name: "dev.llmbutler/net/sse", binaryMessenger: messenger)
    super.init()
    methodChannel.setMethodCallHandler(handle)
    eventChannel.setStreamHandler(self)
  }

  // MARK: - 普通请求（探测 / API）

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "request" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let urlStr = args["url"] as? String,
          let url = URL(string: urlStr) else {
      result(FlutterError(code: "BAD_ARGS", message: "请求地址无效", details: nil))
      return
    }
    let method = args["method"] as? String ?? "GET"
    let headers = args["headers"] as? [String: String] ?? [:]
    let body = args["body"] as? String
    let timeout = (args["timeoutMs"] as? NSNumber)?.doubleValue ?? 15.0

    var req = URLRequest(url: url)
    req.httpMethod = method
    req.timeoutInterval = timeout
    headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
    if let body = body {
      req.httpBody = body.data(using: .utf8)
    }

    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = timeout
    cfg.timeoutIntervalForResource = max(timeout * 2, 30)
    cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
    let session = URLSession(configuration: cfg)
    let task = session.dataTask(with: req) { data, resp, error in
      session.invalidateAndCancel()
      if let error = error {
        result(FlutterError(code: "NET_ERR", message: NativeNetBridge.describe(error), details: nil))
        return
      }
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
      result(["statusCode": code, "body": text])
    }
    task.resume()
  }

  // MARK: - SSE 流式请求

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    guard let args = arguments as? [String: Any],
          let urlStr = args["url"] as? String,
          let url = URL(string: urlStr) else {
      emit(["type": "error", "message": "请求地址无效"])
      return nil
    }
    let method = args["method"] as? String ?? "POST"
    let headers = args["headers"] as? [String: String] ?? [:]
    let body = args["body"] as? String
    let timeout = (args["timeoutMs"] as? NSNumber)?.doubleValue ?? 15.0

    var req = URLRequest(url: url)
    req.httpMethod = method
    req.timeoutInterval = timeout
    headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
    if let body = body {
      req.httpBody = body.data(using: .utf8)
    }

    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = timeout
    cfg.timeoutIntervalForResource = 600
    cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
    let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    self.session = session
    buffer = ""
    errorBody = ""
    statusCode = 0
    let task = session.dataTask(with: req)
    dataTask = task
    task.resume()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    dataTask?.cancel()
    dataTask = nil
    session?.invalidateAndCancel()
    session = nil
    sink = nil
    return nil
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    let http = response as? HTTPURLResponse
    statusCode = http?.statusCode ?? 0
    if statusCode == 200 {
      let rid = http?.value(forHTTPHeaderField: "X-Gateway-Request-Id") ?? ""
      emit(["type": "status", "statusCode": statusCode, "gatewayRid": rid])
    }
    completionHandler(.allow)
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive data: Data
  ) {
    if statusCode != 200 {
      if let chunk = String(data: data, encoding: .utf8) {
        errorBody += chunk
      }
      return
    }
    guard let chunk = String(data: data, encoding: .utf8) else { return }
    buffer += chunk
    while let idx = buffer.firstIndex(of: "\n") {
      let line = String(buffer[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
      buffer.removeSubrange(...idx)
      if line.hasPrefix("data:") {
        emit(["type": "data", "line": line])
      }
    }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: Error?
  ) {
    if let error = error {
      emit(["type": "error", "message": NativeNetBridge.describe(error)])
    } else if statusCode != 200 {
      emit(["type": "error", "statusCode": statusCode, "message": errorBody])
    } else {
      let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
      if tail.hasPrefix("data:") {
        emit(["type": "data", "line": tail])
      }
      emit(["type": "end"])
    }
    dataTask = nil
    session.invalidateAndCancel()
    self.session = nil
  }

  // MARK: - 工具

  private func emit(_ event: [String: Any]) {
    guard let sink = sink else { return }
    DispatchQueue.main.async { sink(event) }
  }

  private static func describe(_ error: Error) -> String {
    let ns = error as NSError
    return "\(ns.localizedDescription)（\(ns.domain) \(ns.code)）"
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nativeNet: NativeNetBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let ok = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    if nativeNet == nil, let vc = window?.rootViewController as? FlutterViewController {
      nativeNet = NativeNetBridge(messenger: vc.binaryMessenger)
    }
    return ok
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if nativeNet == nil {
      nativeNet = NativeNetBridge(messenger: engineBridge.applicationRegistrar.messenger())
    }
  }
}
