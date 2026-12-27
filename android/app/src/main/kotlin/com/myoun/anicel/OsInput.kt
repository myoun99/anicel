package com.myoun.anicel

import android.os.SystemClock
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// H85 (user 2026-11-25, Galaxy Tab: 「S펜으로 호버만 하는데 가끔 클릭이
// 들어가 선이 그어지거나 설정이 열린다」 - the input inspector reads it as a
// `stylus down`): what the window was handed, as Android said it, for the
// inspector's OS lines (lib/src/native/os_input_trace.dart says the
// message). Flutter's engine makes a down of an ACTION_DOWN alone and
// nothing in the app makes one, so whether Android sent one - and after
// what - is the question one look at the device answers. The keys go beside
// it (a lift of F the app never heard).
//
// Read at the window (the activity's dispatch), ahead of every view, and
// said only while the inspector watches ("watch", true or false): unwatched
// an event costs one test.
//
// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
internal object OsInput {
    private var channel: MethodChannel? = null
    private var watched = false

    fun wire(engine: FlutterEngine) {
        watched = false
        channel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "anicel/os_input",
        ).also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "watch") {
                    watched = call.arguments == true
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    private fun say(event: Map<String, Any?>) {
        channel?.invokeMethod("heard", event)
    }

    // A motion event, by the pointer its action is about.
    fun pen(event: MotionEvent) {
        if (!watched) return
        val p = event.actionIndex
        val range = event.device?.getMotionRange(MotionEvent.AXIS_PRESSURE)
        say(
            mapOf(
                "stream" to "pen",
                "tool" to toolName(event.getToolType(p)),
                "action" to MotionEvent.actionToString(event.actionMasked)
                    .removePrefix("ACTION_"),
                "pressure" to event.getPressure(p).toDouble(),
                "least" to range?.min?.toDouble(),
                "most" to range?.max?.toDouble(),
                "buttons" to event.buttonState,
                "flags" to event.flags,
                "source" to event.source,
                "t" to event.eventTime,
                // The stamp the engine gives the app's own event of it
                // (AndroidTouchProcessor), and now, on that clock.
                "stamp" to event.eventTime * 1000,
                "handed" to SystemClock.uptimeMillis() * 1000,
                "x" to event.getX(p).toDouble(),
                "y" to event.getY(p).toDouble(),
            ),
        )
    }

    fun key(event: KeyEvent) {
        if (!watched) return
        say(
            mapOf(
                "stream" to "key",
                "key" to KeyEvent.keyCodeToString(event.keyCode)
                    .removePrefix("KEYCODE_"),
                "action" to when (event.action) {
                    KeyEvent.ACTION_DOWN -> "DOWN"
                    KeyEvent.ACTION_UP -> "UP"
                    else -> "MULTIPLE"
                },
                "repeat" to event.repeatCount,
                "scan" to event.scanCode,
                "flags" to event.flags,
                "meta" to event.metaState,
                "device" to event.deviceId,
                "source" to event.source,
                "t" to event.eventTime,
            ),
        )
    }

    private fun toolName(tool: Int): String = when (tool) {
        MotionEvent.TOOL_TYPE_STYLUS -> "stylus"
        MotionEvent.TOOL_TYPE_ERASER -> "eraser"
        MotionEvent.TOOL_TYPE_FINGER -> "finger"
        MotionEvent.TOOL_TYPE_MOUSE -> "mouse"
        else -> "tool$tool"
    }
}
