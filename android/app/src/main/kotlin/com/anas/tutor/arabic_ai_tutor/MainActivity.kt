package com.anas.tutor.arabic_ai_tutor

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode

class MainActivity : FlutterActivity() {
    // MIUI / HyperOS floating windows and split-screen overlays recreate the
    // activity surface while resizing. A SurfaceView loses its buffer there and
    // the window renders black; the texture path keeps rendering.
    override fun getRenderMode(): RenderMode = RenderMode.texture
}
