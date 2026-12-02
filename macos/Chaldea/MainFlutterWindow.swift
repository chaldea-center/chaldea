import Cocoa
import FlutterMacOS
import WebKit
import webview_flutter_wkwebview

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.collectionBehavior = .fullScreenPrimary

    RegisterGeneratedPlugins(registry: flutterViewController)
    configMethodChannel()

    super.awakeFromNib()
  }
    
  func configMethodChannel() {
    let controller:FlutterViewController = self.contentViewController as! FlutterViewController;
    let channel = FlutterMethodChannel(
      name:"chaldea.narumi.cc/chaldea",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler({
      (call: FlutterMethodCall, result: FlutterResult) -> Void in
        switch call.method {
          case "alwaysOnTop":
            let onTop: Bool? = (call.arguments as? [String: Any])?["onTop"] as? Bool
            if onTop == nil {
              print("[macos] set alwaysOnTop: nil")
              result(false)
            }else{
              print("[macos] set alwaysOnTop: \(onTop!)")
              self.level = onTop! ? NSWindow.Level.floating : NSWindow.Level.normal
              result(true);
            }
            break
          case "setWebViewPageZoom":
            guard let arguments = call.arguments as? [String: Any],
                  let identifier = arguments["id"] as? Int64,
                  let zoom = arguments["zoom"] as? Double,
                  zoom.isFinite, zoom > 0, zoom <= 1 else {
              result(FlutterError(code: "invalid_page_zoom", message: "Invalid WebView identifier or zoom", details: nil))
              return
            }
            guard let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
              forIdentifier: identifier, withPluginRegistry: controller
            ) else {
              result(FlutterError(code: "web_view_unavailable", message: "WKWebView was not found", details: nil))
              return
            }
            webView.pageZoom = CGFloat(zoom)
            result(nil)
          default:
            result(FlutterMethodNotImplemented)
      }
    })
  }
}
