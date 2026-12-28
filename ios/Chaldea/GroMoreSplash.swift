#if canImport(BUAdSDK)
import BUAdSDK
import Flutter
import ObjectiveC
import UIKit

public final class GroMoreSplash: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate, BUMSplashAdDelegate {
    private final class MotionPrivacyProvider: NSObject, BUAdSDKPrivacyProvider {
        func privacyConfig() -> [AnyHashable: Any]? {
            return ["motion_info": "0"]
        }
    }

    private let channel: FlutterMethodChannel
    private weak var scene: UIWindowScene?
    private var pending: FlutterResult?
    private var ad: BUSplashAd?
    private var placement: String?
    private var automatic = false
    private var externalEntry = false
    private var isPresenting = false
    private var exposed = false
    private var backgroundAt: TimeInterval?
    private var minBackgroundDuration: TimeInterval = 0
    private var presentationBudgetMs = 0
    private var cover: UIView?
    private var coverDeadline: DispatchWorkItem?

    private init(channel: FlutterMethodChannel) {
        self.channel = channel
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "chaldea.narumi.cc/splash", binaryMessenger: registrar.messenger())
        let plugin = GroMoreSplash(channel: channel)
        registrar.addMethodCallDelegate(plugin, channel: channel)
        registrar.addSceneDelegate(plugin)
    }

    /// iOS has no vibration permission like Android, so block the SDK's internal
    /// haptic player at runtime. Every lookup validates the class, selector and
    /// type encoding; a future SDK that renames or changes them is skipped
    /// instead of being called with an incompatible signature.
    static func disableHaptics() {
        guard let playerClass = NSClassFromString("CSJHapticPlayer") else { return }
        disableHapticSupport(on: playerClass)
        disableHapticPlayback(on: playerClass)
    }

    private static func disableHapticSupport(on cls: AnyClass) {
        let selector = NSSelectorFromString("supportHaptic")
        guard let method = class_getClassMethod(cls, selector),
              let types = method_getTypeEncoding(method),
              String(cString: types) == "B16@0:8" else { return }
        let block: @convention(block) (AnyObject) -> Bool = { _ in false }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func disableHapticPlayback(on cls: AnyClass) {
        // Blocks the playback entry points used by UGen and content views.
        for name in ["playWithObject:", "playPattern:", "p_playWithParams:", "p_playWithJSonString:"] {
            let selector = NSSelectorFromString(name)
            guard let method = class_getInstanceMethod(cls, selector),
                  let types = method_getTypeEncoding(method),
                  String(cString: types) == "v24@0:8@16" else { continue }
            let block: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        let id = args?["id"] as? String
        switch call.method {
        case "disableMotionInteractions":
            // Unionad uses this shared configuration when it starts the SDK.
            BUAdSDKConfiguration.configuration().privacyProvider = MotionPrivacyProvider()
            result(nil)
        case "isReady": result(isReady)
        case "prepare":
            prepare(args: args, result: result)
        case "show":
            result(show(id: id, trigger: args?["trigger"] as? String, showBy: args?["showBy"] as? NSNumber))
        case "discard": discard(); result(true)
        case "releaseWarm":
            if !isPresenting { removeCover() }
            result(true)
        case "suppressEntry": suppressEntry(); result(true)
        default: result(FlutterMethodNotImplemented)
        }
    }

    private var window: UIWindow? {
        scene?.windows.first(where: { $0.isKeyWindow }) ??
            scene?.windows.first(where: { $0.rootViewController is FlutterViewController })
    }
    private var isReady: Bool { !isPresenting && ad?.mediation?.isReady == true }

    private func prepare(args: [String: Any]?, result: @escaping FlutterResult) {
        let automatic = args?["automatic"] as? Bool == true
        let preload = args?["preload"] as? Bool == true
        guard let id = args?["id"] as? String,
              let minBackgroundMs = args?["minBackgroundMs"] as? Int, minBackgroundMs > 0,
              let presentationBudgetMs = args?["presentationBudgetMs"] as? Int, presentationBudgetMs > 0,
              let window, scene?.activationState == .foregroundActive, !isPresenting,
              !automatic || !externalEntry else {
            result(false)
            return
        }
        discard()
        placement = id
        self.automatic = automatic
        minBackgroundDuration = TimeInterval(minBackgroundMs) / 1000
        self.presentationBudgetMs = presentationBudgetMs
        pending = result
        let slot = BUAdSlot()
        slot.id = id
        slot.adLoadType = preload ? .preload : .load
        let instance = BUSplashAd(slot: slot, adSize: window.bounds.size)
        ad = instance
        instance.delegate = self
        instance.loadData()
    }

    private func show(id: String?, trigger: String?, showBy: NSNumber?) -> Bool {
        guard let showBy, Date().timeIntervalSince1970 * 1000 < showBy.doubleValue else { return false }
        guard id == placement, let ad, let window, isReady, scene?.activationState == .foregroundActive,
              let controller = window.rootViewController, controller.presentedViewController == nil else { return false }
        guard trigger == "test" || !externalEntry else { return false }
        guard trigger != "warm" || (automatic && cover != nil) else { return false }

        isPresenting = true
        exposed = false
        if trigger != "test" {
            if cover == nil { makeCover(in: window) }
            startCoverDeadline()
        }
        ad.showSplashView(inRootViewController: controller)
        return true
    }

    private func event(_ name: String, message: String? = nil) {
        guard let placement else { return }
        var args = ["id": placement]
        if let message { args["message"] = message }
        channel.invokeMethod(name, arguments: args)
    }

    private func discard() {
        let old = ad
        ad = nil
        placement = nil
        isPresenting = false
        exposed = false
        pending?(false)
        pending = nil
        removeCover()
        old?.removeSplashView()
        old?.mediation?.destoryAd()
    }

    private func makeCover(in window: UIWindow) {
        let view = UIView(frame: window.bounds)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.backgroundColor = .systemBackground
        window.addSubview(view)
        cover = view
    }

    private func removeCover() {
        coverDeadline?.cancel()
        coverDeadline = nil
        cover?.removeFromSuperview()
        cover = nil
    }

    private func startCoverDeadline() {
        coverDeadline?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.isPresenting && !self.exposed {
                self.event("error", message: "Splash missed the presentation window")
                self.discard()
            } else {
                self.removeCover()
            }
        }
        coverDeadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(presentationBudgetMs), execute: work)
    }

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        self.scene = scene as? UIWindowScene
        if let options = connectionOptions {
            externalEntry = !options.urlContexts.isEmpty || !options.userActivities.isEmpty ||
                options.notificationResponse != nil || options.shortcutItem != nil
        }
        return false
    }

    public func sceneDidDisconnect(_ scene: UIScene) {
        if scene === self.scene { discard(); self.scene = nil }
    }

    public func sceneDidEnterBackground(_ scene: UIScene) {
        guard scene === self.scene else { return }
        backgroundAt = ProcessInfo.processInfo.systemUptime
        externalEntry = false
        if automatic && isReady, cover == nil, let window { makeCover(in: window) }
    }

    public func sceneWillEnterForeground(_ scene: UIScene) {
        if self.scene == nil { self.scene = scene as? UIWindowScene }
        guard scene === self.scene, let backgroundAt else { return }
        if externalEntry || !automatic ||
            ProcessInfo.processInfo.systemUptime - backgroundAt < minBackgroundDuration || !isReady {
            removeCover()
        } else if cover == nil, let window {
            makeCover(in: window)
        }
    }

    public func sceneDidBecomeActive(_ scene: UIScene) {
        if self.scene == nil { self.scene = scene as? UIWindowScene }
        if scene === self.scene, cover != nil, !isPresenting { startCoverDeadline() }
    }

    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        suppressEntry()
        return false
    }

    public func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
        suppressEntry()
        return false
    }

    private func suppressEntry() {
        externalEntry = true
        if isPresenting && !exposed {
            event("closed")
            discard()
        } else if !isPresenting {
            removeCover()
        }
    }

    public func splashAdRenderSuccess(_ splashAd: BUSplashAd) {
        guard splashAd === ad else { return }
        guard scene?.activationState == .foregroundActive else { discard(); return }
        pending?(true)
        pending = nil
    }

    public func splashAdLoadSuccess(_ splashAd: BUSplashAd) {}
    public func splashAdWillShow(_ splashAd: BUSplashAd) {}
    public func splashAdViewControllerDidClose(_ splashAd: BUSplashAd) {}
    public func splashDidCloseOtherController(_ splashAd: BUSplashAd, interactionType: BUInteractionType) {}
    public func splashVideoAdDidPlayFinish(_ splashAd: BUSplashAd, didFailWithError error: Error?) {}

    public func splashAdLoadFail(_ splashAd: BUSplashAd, error: BUAdError?) { fail(splashAd, error: error) }
    public func splashAdRenderFail(_ splashAd: BUSplashAd, error: BUAdError?) { fail(splashAd, error: error) }
    public func splashAdDidShowFailed(_ splashAd: BUSplashAd, error: Error) { fail(splashAd, error: error as NSError) }

    private func fail(_ splashAd: BUSplashAd, error: NSError?) {
        guard splashAd === ad else { return }
        event("error", message: error.map { "\($0.code), \($0.localizedDescription)" })
        discard()
    }

    public func splashAdDidShow(_ splashAd: BUSplashAd) {
        guard splashAd === ad else { return }
        exposed = true
        removeCover()
        event("exposure")
    }

    public func splashAdDidClose(_ splashAd: BUSplashAd, closeType: BUSplashAdCloseType) {
        guard splashAd === ad else { return }
        event(closeType == .clickSkip ? "skipped" : "closed")
        discard()
    }

    public func splashAdDidClick(_ splashAd: BUSplashAd) {
        if splashAd === ad { event("clicked") }
    }
}
#endif
