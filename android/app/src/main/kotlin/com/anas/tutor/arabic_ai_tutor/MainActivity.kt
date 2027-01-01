package com.anas.tutor.arabic_ai_tutor

import android.Manifest
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val RESEARCH_CHANNEL = "zakerly/research_foreground"
        private const val NOTIFICATION_PERMISSION_REQUEST = 4211
    }

    // MIUI / HyperOS floating windows and split-screen overlays recreate the
    // activity surface while resizing. A SurfaceView loses its buffer there and
    // the window renders black; the texture path keeps rendering.
    override fun getRenderMode(): RenderMode = RenderMode.texture

    // An opaque window avoids the transparent-surface fallback HyperOS uses in
    // floating windows, which blanks the Flutter texture.
    override fun getTransparencyMode(): TransparencyMode = TransparencyMode.opaque

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyOpaqueWindowBackground()
        requestNotificationPermissionIfNeeded()
    }

    /**
     * A transparent window shows uninitialised black while HyperOS Freeform
     * swaps the Flutter surface during a floating-window resize, move or
     * focus change. Painting an opaque theme colour underneath keeps the
     * window readable during the transition instead of flashing black.
     */
    private fun applyOpaqueWindowBackground() {
        window?.setBackgroundDrawableResource(R.color.window_background)
        window?.decorView?.setBackgroundResource(R.color.window_background)
    }

    /**
     * HyperOS freeform/floating windows deliver `onPause` as soon as the
     * window loses focus. Letting FlutterActivity pause there freezes the last
     * frame and leaves a black `SurfaceView` behind, so the engine keeps
     * rendering while the activity lives inside a multi-window container.
     */
    override fun onPause() {
        if (isInMultiWindowMode) return
        super.onPause()
    }

    override fun onMultiWindowModeChanged(
        isInMultiWindowMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onMultiWindowModeChanged(isInMultiWindowMode, newConfig)
        applyOpaqueWindowBackground()
        if (isInMultiWindowMode) {
            // The surface was re-created by the window transition: keep the
            // texture visible without waiting for the next lifecycle event.
            window?.decorView?.visibility = View.VISIBLE
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            RESEARCH_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startResearchForeground", "updateResearchForeground" -> {
                    val title = call.argument<String>("title")
                    val text = call.argument<String>("text")
                    try {
                        if (call.method == "startResearchForeground") {
                            ResearchForegroundService.start(this, title, text)
                        } else {
                            ResearchForegroundService.update(this, title, text)
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("foreground_service_failed", error.message, null)
                    }
                }
                "stopResearchForeground" -> {
                    try {
                        ResearchForegroundService.stop(this)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("foreground_service_failed", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Android 13+ requires an explicit grant before a progress notification shows. */
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) return
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST,
        )
    }
}
