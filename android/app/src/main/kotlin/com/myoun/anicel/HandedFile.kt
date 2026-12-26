package com.myoun.anicel

import android.content.ContentProvider
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.File

// A file of this app's, for the app it is handed to: Android hands one over
// as a document, and only the app it was handed to may read it, that one
// alone (exported="false" and grantUriPermissions in the manifest). The
// picture copied here (OsClipboardWire) and what the share window is opened
// with (ShareSheetWire) both go as this.
//
// The document says the file by its path, so it is answered after Anicel was
// closed too: what takes a shared file may read it whenever it will.
//
// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
class HandedFile : ContentProvider() {
    override fun onCreate() = true

    override fun getType(uri: Uri) = typeOfFileNamed(fileOf(uri).name)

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
                        OpenableColumns.DISPLAY_NAME -> file.name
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

    private fun fileOf(uri: Uri) = File(requireNotNull(uri.path))

    companion object {
        fun uriOf(context: Context, file: File): Uri =
            Uri.Builder()
                .scheme(ContentResolver.SCHEME_CONTENT)
                .authority("${context.packageName}.handed_file")
                .path(file.absolutePath)
                .build()
    }
}

const val ANY_BYTES = "application/octet-stream"

// The type of a file called [name]: its extension's, by the system's own
// table - any bytes where the table has none.
fun typeOfFileNamed(name: String): String {
    val extension = name.substringAfterLast('.', "").lowercase()
    return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
        ?: ANY_BYTES
}
