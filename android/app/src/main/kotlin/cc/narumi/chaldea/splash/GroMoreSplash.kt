package cc.narumi.chaldea.splash

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.ViewGroup
import android.widget.FrameLayout
import com.bytedance.sdk.openadsdk.AdSlot
import com.bytedance.sdk.openadsdk.CSJAdError
import com.bytedance.sdk.openadsdk.CSJSplashAd
import com.bytedance.sdk.openadsdk.TTAdNative
import com.bytedance.sdk.openadsdk.TTAdLoadType
import com.bytedance.sdk.openadsdk.TTAdSdk
import com.bytedance.sdk.openadsdk.mediation.ad.MediationAdSlot
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

internal class GroMoreSplash : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    Application.ActivityLifecycleCallbacks, PluginRegistry.NewIntentListener {
    private lateinit var channel: MethodChannel
    private val handler = Handler(Looper.getMainLooper())
    private var binding: ActivityPluginBinding? = null
    private var pending: MethodChannel.Result? = null
    private var generation = 0
    private var ad: CSJSplashAd? = null
    private var placement: String? = null
    private var automatic = false
    private var showing = false
    private var exposed = false
    private var foreground = false
    private var externalEntry = false
    private var backgroundAt = 0L
    private var minBackgroundMs = 0L
    private var presentationBudgetMs = 0L
    private var cover: FrameLayout? = null
    private val expireCover = Runnable { if (!showing) removeCover() }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "chaldea.narumi.cc/splash")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        detachActivity()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.activity.application.registerActivityLifecycleCallbacks(this)
        binding.addOnNewIntentListener(this)
        externalEntry = isExternal(binding.activity.intent)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        binding?.activity?.application?.unregisterActivityLifecycleCallbacks(this)
        binding?.removeOnNewIntentListener(this)
        discard()
        binding = null
        foreground = false
        backgroundAt = 0
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isReady" -> result.success(isReady())
            "prepare" -> prepare(call, result)
            "show" -> result.success(show(
                call.argument<String>("id"), call.argument<String>("trigger"), call.argument<Number>("showBy")?.toLong()
            ))
            "discard" -> { discard(); result.success(true) }
            "releaseWarm" -> { if (!showing) removeCover(); result.success(true) }
            "suppressEntry" -> { suppressEntry(); result.success(true) }
            else -> result.notImplemented()
        }
    }

    private fun prepare(call: MethodCall, result: MethodChannel.Result) {
        val activity = binding?.activity
        val id = call.argument<String>("id")
        val automatic = call.argument<Boolean>("automatic") == true
        val preload = call.argument<Boolean>("preload") == true
        val minBackgroundMs = call.argument<Number>("minBackgroundMs")?.toLong() ?: 0L
        val presentationBudgetMs = call.argument<Number>("presentationBudgetMs")?.toLong() ?: 0L
        if (activity == null || id == null || !foreground || showing || (automatic && externalEntry) ||
            minBackgroundMs <= 0 || presentationBudgetMs <= 0
        ) {
            result.success(false)
            return
        }
        discard()
        placement = id
        this.automatic = automatic
        this.minBackgroundMs = minBackgroundMs
        this.presentationBudgetMs = presentationBudgetMs
        pending = result
        val token = generation
        val metrics = activity.resources.displayMetrics
        val mediationSlot = MediationAdSlot.Builder()
            .setSplashShakeButton(false)
            .build()
        val slot = AdSlot.Builder()
            .setCodeId(id)
            .setImageAcceptedSize(metrics.widthPixels, metrics.heightPixels)
            .setExpressViewAcceptedSize(metrics.widthPixels / metrics.density, metrics.heightPixels / metrics.density)
            .setAdLoadType(if (preload) TTAdLoadType.PRELOAD else TTAdLoadType.LOAD)
            .setMediationAdSlot(mediationSlot)
            .build()
        try {
            TTAdSdk.getAdManager().createAdNative(activity).loadSplashAd(slot, object : TTAdNative.CSJSplashAdListener {
                override fun onSplashLoadSuccess(loaded: CSJSplashAd?) = Unit
                override fun onSplashLoadFail(error: CSJAdError?) = loadFailed(token, id, error)
                override fun onSplashRenderFail(loaded: CSJSplashAd?, error: CSJAdError?) = loadFailed(token, id, error)
                override fun onSplashRenderSuccess(loaded: CSJSplashAd?) {
                    handler.post {
                        if (token != generation || !foreground) {
                            loaded?.mediationManager?.destroy()
                            if (token == generation) discard()
                        } else if (loaded == null) {
                            event("error", id, "Splash returned no rendered ad")
                            discard()
                        } else {
                            ad = loaded
                            pending?.success(true)
                            pending = null
                        }
                    }
                }
            }, 3500)
        } catch (error: Exception) {
            event("error", id, error.message)
            discard()
        }
    }

    private fun loadFailed(token: Int, id: String, error: CSJAdError?) {
        handler.post {
            if (token != generation) return@post
            event("error", id, error?.let { "${it.code}, ${it.msg}" })
            discard()
        }
    }

    private fun isReady() = !showing && ad?.mediationManager?.isReady == true

    private fun show(id: String?, trigger: String?, showBy: Long?): Boolean {
        if (showBy == null || System.currentTimeMillis() >= showBy) return false
        val current = ad ?: return false
        if (id == null || placement != id || !foreground || !isReady()) return false
        if (trigger != "test" && externalEntry) return false
        if (trigger == "warm" && (!automatic || cover == null)) return false
        val container = cover ?: makeCover() ?: return false
        showing = true
        exposed = false
        current.setSplashAdListener(object : CSJSplashAd.SplashAdListener {
            override fun onSplashAdShow(shown: CSJSplashAd?) {
                if (ad === current) {
                    exposed = true
                    event("exposure", id)
                }
            }
            override fun onSplashAdClick(shown: CSJSplashAd?) {
                if (ad === current) event("clicked", id)
            }
            override fun onSplashAdClose(shown: CSJSplashAd?, closeType: Int) {
                if (ad !== current) return
                event(if (closeType == 1) "skipped" else "closed", id)
                discard()
            }
        })
        return try {
            val view = current.splashView ?: run { discard(); return false }
            (view.parent as? ViewGroup)?.removeView(view)
            container.addView(view)
            true
        } catch (error: Exception) {
            event("error", id, error.message)
            discard()
            false
        }
    }

    private fun event(name: String, id: String, message: String? = null) {
        channel.invokeMethod(name, mapOf("id" to id, "message" to message))
    }

    private fun makeCover(): FrameLayout? {
        val activity = binding?.activity ?: return null
        val root = activity.window.decorView as? ViewGroup ?: return null
        return FrameLayout(activity).also {
            it.setBackgroundColor(Color.BLACK)
            it.isClickable = true
            root.addView(it, ViewGroup.LayoutParams(-1, -1))
            cover = it
        }
    }

    private fun removeCover() {
        handler.removeCallbacks(expireCover)
        val view = cover ?: return
        cover = null
        (view.parent as? ViewGroup)?.removeView(view)
    }

    private fun discard() {
        generation++
        val old = ad
        ad = null
        placement = null
        showing = false
        exposed = false
        pending?.success(false)
        pending = null
        removeCover()
        old?.mediationManager?.destroy()
    }

    override fun onNewIntent(intent: Intent): Boolean {
        if (isExternal(intent)) suppressEntry()
        return false
    }

    private fun suppressEntry() {
        externalEntry = true
        if (showing && !exposed) {
            placement?.let { event("closed", it) }
            discard()
        } else if (!showing) {
            removeCover()
        }
    }

    private fun isExternal(intent: Intent?): Boolean = intent != null &&
        (intent.data != null || intent.clipData != null ||
            (intent.action != null && intent.action != Intent.ACTION_MAIN) || intent.extras?.isEmpty == false)

    override fun onActivityStarted(activity: Activity) {
        if (activity !== binding?.activity || cover == null) return
        if (externalEntry || SystemClock.elapsedRealtime() - backgroundAt < minBackgroundMs || !isReady()) removeCover()
    }

    override fun onActivityResumed(activity: Activity) {
        if (activity !== binding?.activity) return
        foreground = true
        if (cover != null && !showing) handler.postDelayed(expireCover, presentationBudgetMs)
    }

    override fun onActivityPaused(activity: Activity) {
        if (activity === binding?.activity) foreground = false
    }

    override fun onActivityStopped(activity: Activity) {
        if (activity !== binding?.activity) return
        backgroundAt = SystemClock.elapsedRealtime()
        externalEntry = false
        if (!activity.isChangingConfigurations && automatic && isReady() && cover == null) makeCover()
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
