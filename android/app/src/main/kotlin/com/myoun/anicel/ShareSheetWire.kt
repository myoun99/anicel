package com.myoun.anicel

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Parcel
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

// a-finished-film-is-handed-to-another-app-Q1 (user 2026-12-24): finished
// files to another app, through the device's own share window
// (lib/src/native/share_sheet.dart).
//
// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
class ShareSheetWire(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "anicel/share_sheet").setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> open(call.argument<List<String>>("files") ?: emptyList(), result)
                else -> result.notImplemented()
            }
        }
    }

    // Each document's type is asked of its provider, which can be another
    // app's (Google Drive's) - off the main thread.
    private fun open(files: List<String>, result: MethodChannel.Result) {
        Thread {
            val uris = files.map { uriOf(it) }
            val types = uris.map { activity.contentResolver.getType(it) ?: ANY_BYTES }
            activity.runOnUiThread { result.success(show(uris, types.distinct())) }
        }.start()
    }

    // A document that has no path is said by its URI already.
    private fun uriOf(file: String): Uri =
        if (file.startsWith("${ContentResolver.SCHEME_CONTENT}://")) {
            Uri.parse(file)
        } else {
            HandedFile.uriOf(activity, File(file))
        }

    // What came of it, as Dart's ShareAnswer spells it. Android refuses a
    // window with a document this app may not hand on.
    private fun show(uris: List<Uri>, types: List<String>): String {
        if (uris.isEmpty()) {
            return "refused"
        }
        val send = Intent().apply {
            type = typeOfAll(types)
            if (uris.size == 1) {
                action = Intent.ACTION_SEND
                putExtra(Intent.EXTRA_STREAM, uris.single())
            } else {
                action = Intent.ACTION_SEND_MULTIPLE
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
            }
            // What is named here is what the app picked may read.
            clipData = ClipData(
                ClipDescription(null, types.toTypedArray()),
                ClipData.Item(uris.first()),
            ).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val window = Intent.createChooser(send, null)
        if (sizeOf(window) > MOST_SAID) {
            return "tooMany"
        }
        return try {
            activity.startActivity(window)
            "opened"
        } catch (_: RuntimeException) {
            "refused"
        }
    }

    private fun sizeOf(intent: Intent): Int {
        val parcel = Parcel.obtain()
        return try {
            intent.writeToParcel(parcel, 0)
            parcel.dataSize()
        } finally {
            parcel.recycle()
        }
    }

    // The one type a share of [types] says: theirs where they are one, their
    // family's where only that is ("image/*"), anything otherwise.
    private fun typeOfAll(types: List<String>): String {
        val families = types.map { it.substringBefore('/') }.distinct()
        return when {
            types.size == 1 -> types.single()
            families.size == 1 -> "${families.single()}/*"
            else -> "*/*"
        }
    }

    private companion object {
        // Android starts a window with one message of at most half its
        // buffer of a megabyte, its own words in it too. One past that is
        // never sent and nobody is told: startActivity answers as ever, and
        // no window comes (Android 17, 1000 pictures - 552152 bytes).
        const val MOST_SAID = 400 * 1024
    }
}
