package com.myoun.anicel

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

// a-picture-copied-elsewhere-pastes-into-the-canvas (user 2026-12-20): the
// pictures other apps copy, and the ones this one copies for them
// (lib/src/native/os_clipboard.dart says what is asked of every runner).
//
// Android numbers no copies: the time one was made, which its description
// says, tells them apart. It lets an app look only while that app has the
// focus, so the window says it as it gets it (MainActivity). What is ASKED
// here is the description alone - Android shows the user a message when an
// app reads another one's copy, which is only done for a paste.
//
// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
class OsClipboardWire(private val context: Context, messenger: BinaryMessenger) {
    private val clipboard =
        context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    private val channel = MethodChannel(messenger, "anicel/os_clipboard")
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(state())
                "read" -> read(result)
                "put" -> put(call.arguments<ByteArray>(), result)
                else -> result.notImplemented()
            }
        }
        clipboard.addPrimaryClipChangedListener { tell() }
    }

    fun tell() {
        channel.invokeMethod("changed", state())
    }

    private fun state(): Map<String, Any> {
        val said = clipboard.primaryClipDescription
        // A copy this app put there goes by the number it was put under: it
        // was put as the app left, when its time cannot be asked.
        val own = said?.extras?.getLong(PUT_AS, 0L) ?: 0L
        return mapOf(
            "change" to if (own != 0L) own else said?.timestamp ?: 0L,
            "picture" to (said?.hasMimeType("image/*") == true),
            "words" to (said?.hasMimeType("text/*") == true),
        )
    }

    private fun read(result: MethodChannel.Result) {
        val clip = clipboard.primaryClip
        val uris = (0 until (clip?.itemCount ?: 0)).mapNotNull { clip?.getItemAt(it)?.uri }
        Thread {
            val png = uris.firstNotNullOfOrNull { pngAt(it) }
            main.post { result.success(png) }
        }.start()
    }

    // A PNG as it is - decoded, a clear pixel's colour would be rounded.
    private fun pngAt(uri: Uri): ByteArray? =
        try {
            val resolver = context.contentResolver
            if (resolver.getType(uri) == PNG) {
                resolver.openInputStream(uri)?.use { it.readBytes() }
            } else {
                decoded(resolver, uri)
            }
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }

    private fun decoded(resolver: ContentResolver, uri: Uri): ByteArray {
        val picture =
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, _, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        val out = ByteArrayOutputStream()
        picture.compress(Bitmap.CompressFormat.PNG, 100, out)
        picture.recycle()
        return out.toByteArray()
    }

    private fun put(png: ByteArray?, result: MethodChannel.Result) {
        if (png == null) {
            result.success(null)
            return
        }
        Thread {
            val putAs = -System.currentTimeMillis()
            val written =
                try {
                    CopiedPicture.write(context, png)
                } catch (_: IOException) {
                    null
                }
            main.post {
                if (written == null) {
                    result.success(null)
                } else {
                    clipboard.setPrimaryClip(clipOf(written, putAs))
                    result.success(mapOf("change" to putAs, "picture" to true, "words" to false))
                }
            }
        }.start()
    }

    private fun clipOf(picture: Uri, putAs: Long): ClipData {
        val said = ClipDescription("Anicel", arrayOf(PNG))
        said.extras = PersistableBundle().apply { putLong(PUT_AS, putAs) }
        return ClipData(said, ClipData.Item(picture))
    }

    private companion object {
        const val PNG = "image/png"
        const val PUT_AS = "com.myoun.anicel.PUT_AS"
    }
}

// The one picture this app has on the clipboard, for the app that pastes it
// (HandedFile).
private object CopiedPicture {
    // In a folder of its own each time, so an app still reading the one
    // before it never finds another picture there.
    @Throws(IOException::class)
    fun write(context: Context, png: ByteArray): Uri {
        val copies = File(context.cacheDir, "copied_picture")
        val own = File(copies, "${System.currentTimeMillis()}")
        own.mkdirs()
        val file = File(own, "Anicel.png")
        file.writeBytes(png)
        copies.listFiles()?.filter { it != own }?.forEach { it.deleteRecursively() }
        return HandedFile.uriOf(context, file)
    }
}
