package com.myoun.anicel

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentProvider
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PersistableBundle
import android.provider.OpenableColumns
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
                    result.success(mapOf("change" to putAs, "picture" to true))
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

// The one picture this app has on the clipboard, for the app that pastes it:
// Android hands a picture over as a document, and lets the pasting app read
// the one it was handed (grantUriPermissions in the manifest).
class CopiedPicture : ContentProvider() {
    override fun onCreate() = true

    override fun getType(uri: Uri) = "image/png"

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
        ParcelFileDescriptor.open(fileOf(uri), ParcelFileDescriptor.MODE_READ_ONLY)

    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor {
        val asked =
            projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val file = fileOf(uri)
        return MatrixCursor(asked, 1).apply {
            addRow(
                asked.map {
                    when (it) {
                        OpenableColumns.DISPLAY_NAME -> "Anicel.png"
                        OpenableColumns.SIZE -> file.length()
                        else -> null
                    }
                },
            )
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<String>?,
    ) = 0

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0

    // Its name alone: the folder is this class's to say.
    private fun fileOf(uri: Uri) =
        File(folderIn(requireNotNull(context)), File(uri.lastPathSegment ?: "").name)

    companion object {
        private fun folderIn(context: Context) = File(context.cacheDir, "copied_picture")

        // Under a name of its own each time, so an app still reading the one
        // before it never finds another picture there.
        @Throws(IOException::class)
        fun write(context: Context, png: ByteArray): Uri {
            val folder = folderIn(context)
            folder.mkdirs()
            val file = File(folder, "${System.currentTimeMillis()}.png")
            file.writeBytes(png)
            folder.listFiles()?.filter { it != file }?.forEach { it.delete() }
            return Uri.Builder()
                .scheme(ContentResolver.SCHEME_CONTENT)
                .authority("${context.packageName}.copied_picture")
                .appendPath(file.name)
                .build()
        }
    }
}
