package io.github.ccch1mneyyy.dsh_app

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Display
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.github.ccch1mneyyy.dsh_app.runtime.AndroidBackgroundProtection
import io.github.ccch1mneyyy.dsh_app.runtime.LaunchStart
import io.github.ccch1mneyyy.dsh_app.text.CachedTextActions
import java.lang.ref.WeakReference
import java.util.TimeZone

/**
 * Stores the custom display densityDpi for exact integer pixel mapping.
 * Default 320 dpi = exact 2.0x density (OPPO Pad 4 Pro 3392x2400 -> 1696x1200 CSS px).
 * 0 = follow system default density.
 */
object DisplayDensityPrefs {
    private const val PREFS = "dsh_tablet_display"
    private const val KEY_DPI = "target_dpi"
    const val DEFAULT_DPI = 320

    fun targetDpi(context: Context): Int =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY_DPI, DEFAULT_DPI)

    fun setTargetDpi(context: Context, dpi: Int) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putInt(KEY_DPI, dpi).apply()
    }
}

class MainActivity : FlutterActivity() {
    private var appChannel: MethodChannel? = null
    private var textActions: CachedTextActions? = null

    override fun attachBaseContext(newBase: Context) {
        val targetDpi = DisplayDensityPrefs.targetDpi(newBase)
        if (targetDpi > 0) {
            val config = Configuration(newBase.resources.configuration)
            config.densityDpi = targetDpi
            super.attachBaseContext(newBase.createConfigurationContext(config))
        } else {
            super.attachBaseContext(newBase)
        }
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine = DshFlutterEngine.getOrCreate(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        LaunchStart.onActivityCreate(this)
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) window.setDecorFitsSystemWindows(false)
        current = WeakReference(this)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        cachedMaxMode = null
        textActions?.forget()
    }

    override fun onStart() {
        super.onStart()
        AndroidBackgroundProtection.get(this).setAppVisible(true)
    }

    override fun onStop() {
        AndroidBackgroundProtection.get(this).setAppVisible(false)
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        inForeground = true
        textActions?.forget()
        applyRefreshRate()
    }

    override fun onPause() {
        inForeground = false
        applyRefreshRate()
        super.onPause()
    }

    private fun applyRefreshRate() {
        val want = if (inForeground && (refreshMode == "max" || (refreshMode != "system" && framesActive))) {
            maxDisplayMode()
        } else null
        val target = want?.modeId ?: 0
        if (window.attributes.preferredDisplayModeId != target) {
            window.attributes = window.attributes.apply { preferredDisplayModeId = target }
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val cached = votedView?.get()
        val view = if (cached != null && cached.isAttachedToWindow) {
            cached
        } else {
            flutterSurfaceView(findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)) ?: return
        }
        if (view !== cached) {
            votedView = WeakReference(view)
            view.holder.addCallback(object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) = applyRefreshRate()
                override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}
                override fun surfaceDestroyed(holder: SurfaceHolder) {}
            })
        }
        val surface = view.holder.surface
        if (surface.isValid) surface.setFrameRate(want?.refreshRate ?: 0f, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
    }

    private fun maxDisplayMode(): Display.Mode? {
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay
        val now = display.mode
        val cached = cachedMaxMode
        if (cached != null && display.displayId == cachedDisplayId &&
            now.physicalWidth == cachedWidth && now.physicalHeight == cachedHeight) {
            return cached
        }
        val best = display.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate }
        cachedDisplayId = display.displayId
        cachedWidth = now.physicalWidth
        cachedHeight = now.physicalHeight
        cachedMaxMode = best
        return best
    }

    private var cachedMaxMode: Display.Mode? = null
    private var cachedDisplayId: Int = Display.INVALID_DISPLAY
    private var cachedWidth: Int = 0
    private var cachedHeight: Int = 0
    private var votedView: WeakReference<SurfaceView>? = null
    private var framesActive = false

    private fun flutterSurfaceView(view: View?): SurfaceView? {
        if (view is SurfaceView) return view
        if (view is ViewGroup) {
            for (index in 0 until view.childCount) {
                flutterSurfaceView(view.getChildAt(index))?.let { return it }
            }
        }
        return null
    }

    private fun currentDisplayMetrics(): Map<String, Any> {
        val dm = resources.displayMetrics
        @Suppress("DEPRECATION")
        val mode = windowManager.defaultDisplay.mode
        val physW = mode.physicalWidth
        val physH = mode.physicalHeight
        val isLandscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        val orientW = if (isLandscape) maxOf(physW, physH) else minOf(physW, physH)
        val orientH = if (isLandscape) minOf(physW, physH) else maxOf(physW, physH)
        val density = dm.density
        return mapOf(
            "physicalWidth" to orientW,
            "physicalHeight" to orientH,
            "densityDpi" to dm.densityDpi,
            "density" to density.toDouble(),
            "logicalWidth" to (orientW / density).toInt(),
            "logicalHeight" to (orientH / density).toInt(),
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        textActions = CachedTextActions.install(flutterEngine)
        appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dsh/app")
        appChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "getTimeZoneId" -> result.success(TimeZone.getDefault().id)
                "getDisplayDpi" -> result.success(DisplayDensityPrefs.targetDpi(applicationContext))
                "setDisplayDpi" -> {
                    val dpi = call.argument<Int>("dpi") ?: DisplayDensityPrefs.DEFAULT_DPI
                    DisplayDensityPrefs.setTargetDpi(applicationContext, dpi)
                    result.success(null)
                    recreate()
                }
                "getDisplayMetrics" -> result.success(currentDisplayMetrics())
                "setRefreshRateMode" -> {
                    when (call.argument<String>("mode")) {
                        "auto", "max", "system" -> refreshMode = call.argument<String>("mode")!!
                    }
                    applyRefreshRate()
                    result.success(null)
                }
                "setFrameActive" -> {
                    framesActive = call.argument<Boolean>("active") ?: framesActive
                    applyRefreshRate()
                    result.success(null)
                }
                "bringToFront" -> {
                    startActivity(
                        Intent(this, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        appChannel?.setMethodCallHandler(null)
        appChannel = null
        textActions = null
        votedView = null
        cachedMaxMode = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)

    companion object {
        private var refreshMode = "auto"

        @Volatile var inForeground = false
            private set

        @Volatile var current: WeakReference<MainActivity>? = null
            private set
    }
}
