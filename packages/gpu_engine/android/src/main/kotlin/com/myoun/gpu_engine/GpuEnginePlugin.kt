package com.myoun.gpu_engine

import android.content.Context
import android.graphics.PixelFormat
import android.hardware.HardwareBuffer
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/**
 * The Android half of the GPU engine's way to the screen
 * (gpu-engine-skeleton): a Flutter texture of the AHardwareBuffer an
 * engine surface lives in, one buffer for the texture's life — Flutter's
 * `createHardwareBufferTexture`, which Anicel's Flutter patches 0006 · 0007
 * add (tool/flutter_engine/3.47.4). The surfaces are shown turn about as on
 * every other platform (rust/src/platform/android.rs).
 */
class GpuEnginePlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var textures: TextureRegistry
    private val entries = HashMap<Long, TextureRegistry.TextureEntry>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Before Dart's main can open a sound device: cpal's AAudio host
        // asks the JVM through this context, and died without it (board
        // android-dies-opening-the-sound-output).
        handAndroidContext(binding.applicationContext)
        textures = binding.textureRegistry
        channel = MethodChannel(binding.binaryMessenger, "gpu_engine")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "register" -> {
                val buffer = hardwareBufferOf(call.argument<Number>("buffer")!!.toLong())
                if (buffer == null) {
                    result.error("no_buffer", "the surface has no AHardwareBuffer", null)
                    return
                }
                val entry =
                    try {
                        hardwareBufferTexture(buffer, call.argument<Number>("readSignal")!!.toLong())
                    } catch (refused: UnsupportedOperationException) {
                        buffer.close()
                        result.error("no_texture", "Flutter takes no HardwareBuffer texture: ${refused.message}", null)
                        return
                    }
                entries[entry.id()] = entry
                result.success(entry.id())
            }
            "release" -> {
                entries.remove(call.argument<Number>("textureId")!!.toLong())?.release()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Before Flutter destroys the engine and its isolate: the engine
        // tells it nothing from here on — a listener called once its
        // isolate has gone ends the process, and this process may stay
        // for an engine after it (rust/src/told.rs).
        theAppGoes()
        channel.setMethodCallHandler(null)
        entries.values.forEach { it.release() }
        entries.clear()
    }

    /**
     * Flutter's `createHardwareBufferTexture(buffer, readSignal)`, which only
     * Anicel's engine has (patches 0006 · 0007 — [readSignal] is the engine's
     * `gpu_engine_screen_read` the GPU's reads are told to). Asked for by name, not linked, so the app
     * still builds against Flutter's own engine — CI's debug APK, or a
     * build made without the patched artifacts — where the screen is then
     * refused by name (`path … refused: Flutter takes no HardwareBuffer
     * texture`) instead of the build failing (board
     * the-galaxy-tab-canvas-went-slow-on-build-1095, 관제 2026-11-24).
     */
    private fun hardwareBufferTexture(
        buffer: HardwareBuffer,
        readSignal: Long,
    ): TextureRegistry.TextureEntry {
        val create =
            try {
                textures.javaClass.getMethod(
                    "createHardwareBufferTexture",
                    HardwareBuffer::class.java,
                    java.lang.Long.TYPE,
                )
            } catch (missing: NoSuchMethodException) {
                throw UnsupportedOperationException("this engine is not Anicel's (patch 0007)")
            }
        return try {
            create.invoke(textures, buffer, readSignal) as TextureRegistry.TextureEntry
        } catch (thrown: java.lang.reflect.InvocationTargetException) {
            throw thrown.targetException
        }
    }

    /**
     * The HardwareBuffer of [buffer], a surface's AHardwareBuffer
     * (`gpu_engine_surface_handle`), with a reference of its own that
     * Flutter's texture takes over; null when there is none
     * (rust/src/platform/android.rs).
     */
    private external fun hardwareBufferOf(buffer: Long): HardwareBuffer?

    /**
     * Hands the engine the application's context, once for the process
     * (rust/native/audio_device/src/android.rs).
     */
    private external fun handAndroidContext(context: Context)

    /** The app goes: passed to the engine's one door (rust/src/told.rs). */
    private external fun theAppGoes()

    companion object {
        init {
            // The engine's code asset, built by hook/build.dart.
            System.loadLibrary("gpu_engine_core")
        }

        /**
         * What lies beneath [view], which Flutter draws on, is seen where
         * Flutter draws nothing: the picture the engine puts up there while
         * a stroke is drawn (rust/src/platform/under/handed.rs). Told as the
         * view is made, before it has a surface.
         *
         * The view stays where it was, under the window's own views: only
         * its format says that not all of it is covered. ⛔Not
         * Flutter's transparent mode, which lifts the view over them.
         */
        fun seenThrough(view: SurfaceView) {
            view.holder.setFormat(PixelFormat.TRANSLUCENT)
            view.holder.addCallback(
                object : SurfaceHolder.Callback {
                    override fun surfaceCreated(holder: SurfaceHolder) = drawsOn(holder.surface)

                    override fun surfaceChanged(
                        holder: SurfaceHolder,
                        format: Int,
                        width: Int,
                        height: Int,
                    ) = Unit

                    override fun surfaceDestroyed(holder: SurfaceHolder) = drawsOn(null)
                },
            )
        }

        /**
         * Flutter's view draws on [surface] from here on, or on nothing till
         * the next (rust/native/display/src/android.rs).
         */
        @JvmStatic
        private external fun drawsOn(surface: Surface?)
    }
}
