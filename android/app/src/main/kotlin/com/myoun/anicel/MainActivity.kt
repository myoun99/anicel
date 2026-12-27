package com.myoun.anicel

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.system.ErrnoException
import android.system.Os
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import com.myoun.gpu_engine.GpuEnginePlugin
import com.myoun.gpu_engine.PenPoints
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap

// SAVE-1c: the storage channel - the Android real-path model.
//
// The app works on REAL file paths (the desktop model): the app's
// project home is the PUBLIC Documents folder (visible in 내 파일/Files
// apps). Shared storage needs All-Files access, granted through the
// system settings toggle this channel opens.
//
// PICK-7: a document with NO filesystem path behind it (Google Drive and
// its kind) is no longer turned away. It is handed to Dart as its URI,
// copied into the app to be worked on, and written back whole through the
// provider after each save - see ProviderDocuments on the Dart side.
class MainActivity : FlutterActivity() {
    // AUDIO-PRO R5: the mic grant is a system dialog whose answer arrives
    // in a callback; the channel result waits here for it.
    private var pendingMicResult: MethodChannel.Result? = null

    // H69 (user 2026-11-24, Galaxy Tab: 「앱 기동후 선긋고 언두 키보드로하면
    // 안먹어. b같은거 누르면 되」): the window comes up in touch mode with no
    // view focused - Android gives none on its own there since API 28 - and
    // a key reaches a view only through focus. Flutter's view takes every
    // touch itself (its onTouchEvent never asks for focus as a view's own
    // does), so only a key that types something, which takes the window out
    // of touch mode, gave it focus: Ctrl+Z types nothing (measured on the
    // emulator 11-24: before B every key went to a window with no focus).
    // Whenever the window is in front with nothing focused, Flutter's view
    // is - every key the hardware sends then reaches it.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && currentFocus == null) {
            findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)?.requestFocus()
        }
        // What was copied while another app was in front.
        if (hasFocus) {
            osClipboard?.tell()
        }
    }

    private var osClipboard: OsClipboardWire? = null

    // A stroke is seen beneath what Flutter draws, in no frame of its
    // (card a-stroke-trails-three-times-tvpaints).
    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(flutterSurfaceView)
        GpuEnginePlugin.seenThrough(flutterSurfaceView)
    }

    // I-104 (user 2026-10-15: 「아이패드같은거 조작안하면 화면 꺼지는데 …
    // 안꺼지도록」; I-104-Q1, 2026-10-16: on the iPad and Android, always
    // while the app is in front). The flag is the WINDOW's, and Android
    // honours it only while that window is shown, so leaving the app hands
    // the screen back to the system's own timeout with nothing to undo here.
    // The desktops keep their OS's display settings - the same answer.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // H56 (user 2026-11-14: 「플랫폼 구분없이 통합해결」): every
        // sample Android batched into a touch event goes into the line,
        // each at its own time - written before Flutter's view hears the
        // event, which goes on to it untouched (PenPoints).
        findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)?.setOnTouchListener { _, event ->
            PenPoints.write(event)
            false
        }
        preferTheFastestDisplayMode()
        // The file that started the app (hand) - on a FRESH start only: an
        // activity brought back, restored or reopened from Recents, is handed
        // the intent it first started with again, and those files were
        // opened then.
        val broughtBack = savedInstanceState != null ||
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (!broughtBack) {
            hand(intent)
        }
    }

    // A file handed while Anicel runs: launchMode singleTask brings this
    // activity forward rather than standing up another
    // (AndroidManifest.xml says why).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        hand(intent)
    }

    // open-door-android-share (F-282-Q5, 유저 2026-10-09: 「추천대로. 최대한
    // 통일하고싶음」): what another app opens Anicel with (VIEW) or shares
    // with it (SEND, SEND_MULTIPLE) goes through the one door a drop goes
    // through. Each file is said to Dart as a pick says it (pickedItem), on
    // the channel the Windows runner says a second Anicel's files on
    // (lib/src/native/handed_files.dart) - held until the first frame: before
    // it nothing in Dart hears the channel, as on Windows.
    // test/architecture/a_file_another_app_hands_goes_through_the_door_test.dart
    // reads these.
    private val handedFilesChannel = "anicel/handed_files"
    private val openHanded = "open"
    private var handedFiles: MethodChannel? = null
    private var heldForTheFirstFrame: MutableList<Map<String, Any?>>? =
        mutableListOf()

    private fun hand(intent: Intent) {
        if (!handsFiles(intent)) {
            return
        }
        val items = documentUris(intent).mapNotNull {
            pickedItem(it, isFolder = false)
        }
        if (items.isEmpty()) {
            return
        }
        val held = heldForTheFirstFrame
        if (held != null) {
            held.addAll(items)
        } else {
            handedFiles?.invokeMethod(openHanded, items)
        }
    }

    // The three intents that hand files - every other one, the launcher's
    // own first, hands none.
    private fun handsFiles(intent: Intent): Boolean = when (intent.action) {
        Intent.ACTION_VIEW, Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> true
        else -> false
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        val held = heldForTheFirstFrame ?: return
        heldForTheFirstFrame = null
        if (held.isNotEmpty()) {
            handedFiles?.invokeMethod(openHanded, held)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "qa_storage",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAllFilesAccessGranted" -> result.success(isAllFilesAccessGranted())
                "requestAllFilesAccess" -> {
                    requestAllFilesAccess()
                    result.success(null)
                }
                "appDocumentsPath" -> result.success(appDocumentsPath())
                // The app's own folder (app_support_path.dart): filesDir,
                // which an update keeps - not the code_cache Dart's temp
                // directory is, which every update empties (board
                // android-settings-live-in-the-code-cache).
                "appSupportPath" -> result.success(filesDir.absolutePath)
                "bundledFiles" ->
                    result.success(
                        bundledFiles(call.arguments<List<String>>() ?: emptyList()),
                    )
                "requestMicrophone" -> requestMicrophone(result)
                "pickProjectFolder" ->
                    pickProjectFolder(call.argument<String>("initialDirectory"), result)
                "pickFiles" ->
                    pickFiles(
                        call.argument<List<String>>("mimeTypes") ?: emptyList(),
                        call.argument<Boolean>("allowMultiple") ?: false,
                        result,
                    )
                // Android hands out durable real paths, so there is no
                // bookmark to resolve and no scope to re-acquire. It
                // answers honestly rather than pretending.
                "exportFile" ->
                    exportFile(
                        call.argument<String>("sourcePath"),
                        call.argument<String>("suggestedName"),
                        result,
                    )
                "resolveBookmark" ->
                    result.success(mapOf("status" to "unavailable"))
                "copyDocument" ->
                    copyDocument(
                        call.argument<String>("uri"),
                        call.argument<String>("destinationPath"),
                        result,
                    )
                "cancelDocumentCopy" -> {
                    call.argument<String>("destinationPath")?.let {
                        cancelledTransfers.add(it)
                    }
                    result.success(null)
                }
                "writeDocument" ->
                    writeDocument(
                        call.argument<String>("uri"),
                        call.argument<String>("sourcePath"),
                        result,
                    )
                "writeDocumentSpans" ->
                    writeDocumentSpans(
                        call.argument<String>("uri"),
                        call.argument<String>("sourcePath"),
                        DocumentSplice.of(call),
                        result,
                    )
                "documentTransferred" ->
                    result.success(transfers[call.argument<String>("path") ?: ""])
                // A folder with no filesystem path (a Drive folder), worked
                // through its documents: the one called a name in it, made
                // where missing, and the files in it. Off the main thread:
                // a provider may answer slowly.
                "documentIn" -> {
                    val uri = call.argument<String>("uri")
                    val name = call.argument<String>("name")
                    val isFolder = call.argument<Boolean>("folder") ?: false
                    if (uri.isNullOrEmpty() || name.isNullOrEmpty()) {
                        result.success(mapOf("status" to "unavailable"))
                    } else {
                        Thread {
                            answerOnMain(result, documentIn(Uri.parse(uri), name, isFolder))
                        }.start()
                    }
                }
                "documentsIn" -> {
                    val uri = call.argument<String>("uri")
                    if (uri.isNullOrEmpty()) {
                        result.success(mapOf("status" to "unavailable"))
                    } else {
                        Thread {
                            answerOnMain(result, documentsIn(Uri.parse(uri)))
                        }.start()
                    }
                }
                // F-608 (board recent-drive-document-opens-without-percent):
                // what the provider says of a document a new run reopens -
                // its size, for the copy's percent - the same question a
                // pick asks. Off the main thread: a provider may answer
                // slowly.
                "describeDocument" -> {
                    val uri = call.argument<String>("uri")
                    if (uri.isNullOrEmpty()) {
                        result.success(null)
                    } else {
                        Thread {
                            answerOnMain(result, documentItem(Uri.parse(uri)))
                        }.start()
                    }
                }
                // H73: a document a save window made, called by the name Dart
                // says (the extension the user's name left out). What the
                // name is, is Dart's (folder_pick_flow.dart, the one place);
                // this only renames. Off the main thread: a provider may
                // answer slowly. Unavailable when the provider refuses.
                "renameDocument" -> {
                    val uri = call.argument<String>("uri")
                    val name = call.argument<String>("name")
                    if (uri.isNullOrEmpty() || name.isNullOrEmpty()) {
                        result.success(mapOf("status" to "unavailable"))
                    } else {
                        Thread {
                            answerOnMain(result, renamedDocument(Uri.parse(uri), name))
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
        handedFiles = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            handedFilesChannel,
        )
        // I-103-Q1: the battery the top strip shows - the one question
        // DeviceBattery asks every platform.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "anicel/battery",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(batteryReading())
                else -> result.notImplemented()
            }
        }
        // a-held-flip-key-steps-once-on-the-ipad-Q1 (user 2026-11-27,
        // app-os-pace): the pace the app repeats a key held at - Android's
        // own (lib/src/native/os_key_repeat.dart).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "anicel/key_repeat",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(keyRepeatPace())
                else -> result.notImplemented()
            }
        }
        // F-627-Q4 (user 2026-12-03): a project tab closed tells the Dart VM
        // memory is low, so it collects what the tab's cels held - the one
        // public call for it, Android's (lib/src/native/vm_low_memory.dart).
        //
        // UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "anicel/vm_low_memory",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "tell" -> {
                    flutterEngine.dartExecutor.notifyLowMemoryWarning()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // What is tried of the pen that is Android's to give, as the app says
        // (lib/src/native/runners_pen_trials.dart): one over the glass handed
        // on as soon as Android has it.
        //
        // UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "anicel/pen_trials",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hoverAtOnce" -> {
                    handHoverOnAtOnce(call.arguments == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        osClipboard =
            OsClipboardWire(
                applicationContext,
                flutterEngine.dartExecutor.binaryMessenger,
            )
        ShareSheetWire(this, flutterEngine.dartExecutor.binaryMessenger)
        wearPictureCursors(flutterEngine)
        OsInput.wire(flutterEngine)
    }

    // The pace as OsKeyRepeat.paceOf reads it, in milliseconds: how long a
    // key is held before its first repeat, and between its repeats.
    //
    // UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
    private fun keyRepeatPace(): Map<String, Any> {
        return mapOf(
            "delay" to ViewConfiguration.getKeyRepeatTimeout(),
            "interval" to ViewConfiguration.getKeyRepeatDelay(),
        )
    }

    // Of every pointer: the call is of a class of devices, and a pen's is a
    // mouse's and a finger's too. A finger's is handed over at once already,
    // from its press on (FlutterView's own ask).
    private fun handHoverOnAtOnce(on: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return
        }
        findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)?.requestUnbufferedDispatch(
            if (on) InputDevice.SOURCE_CLASS_POINTER else InputDevice.SOURCE_CLASS_NONE,
        )
    }

    // The battery as DeviceBattery.readingOf reads it - "percent", and
    // "charging" for ON POWER (plugged in, charging or already full) - or
    // null where there is none. The battery broadcast is sticky: asked for
    // with no receiver, it hands back the last one and registers nothing.
    private fun batteryReading(): Map<String, Any>? {
        val battery = registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        ) ?: return null
        if (!battery.getBooleanExtra(BatteryManager.EXTRA_PRESENT, true)) {
            return null
        }
        val level = battery.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = battery.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) {
            return null
        }
        return mapOf(
            "percent" to level * 100 / scale,
            "charging" to
                (battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0),
        )
    }

    // F-193 (user 2026-09-27, Android): a pen hovering over a tool button
    // and then lifted away left the button lit - its hover never ended.
    //
    // Flutter's Android embedding drops ACTION_HOVER_EXIT: FlutterView hands
    // the framework HOVER_MOVE and SCROLL only (its own TODO: "implementing
    // ADD, REMOVE"). So a pen leaving hover range is never said to have left,
    // and every MouseRegion it was over keeps its hover until the pen comes
    // back somewhere else. iOS (UIHoverGestureRecognizer's end) and Windows
    // (WM_POINTERLEAVE) do send the leave; this is the Android gap only.
    //
    // The exit is handed on as a hover FAR outside the window, in order with
    // the events around it - synchronously, before the ACTION_DOWN that
    // follows when the pen touches rather than leaves. The framework's hit
    // test finds nothing there and exits every region the pen was over,
    // exactly as a real leave would.
    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean {
        OsInput.pen(ev)
        val handled = super.dispatchGenericMotionEvent(ev)
        if (ev.actionMasked == MotionEvent.ACTION_HOVER_EXIT &&
            ev.getToolType(0) == MotionEvent.TOOL_TYPE_STYLUS
        ) {
            val flutterView: View? = findViewById(FlutterActivity.FLUTTER_VIEW_ID)
            if (flutterView != null) {
                val away = MotionEvent.obtain(ev)
                away.action = MotionEvent.ACTION_HOVER_MOVE
                away.setLocation(-100000f, -100000f)
                flutterView.onGenericMotionEvent(away)
                away.recycle()
            }
        }
        return handled
    }

    // H85: every touch and key the window is handed, as Android said it,
    // for the input inspector's OS lines (OsInput) - and on, untouched.
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        OsInput.pen(ev)
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        OsInput.key(event)
        return super.dispatchKeyEvent(event)
    }

    // PICK-2: the path grant. The Result waits here the same way the mic
    // grant does - the answer arrives in onActivityResult. ONE waiter for
    // both modes: only one picker can be on screen, and the request code
    // says which one came back.
    private var pendingPickResult: MethodChannel.Result? = null

    // 4801 and 4802 are taken by the two permission requests below.
    private val folderPickRequestCode = 4803
    private val filePickRequestCode = 4804
    private val exportRequestCode = 4805

    // PICK-2: asks the system for a folder, then converts what it hands back
    // into a REAL PATH.
    //
    // ACTION_OPEN_DOCUMENT_TREE returns a SAF tree Uri, and this app is
    // built on real paths end to end: incremental saves rewrite the single
    // `.anicel` ZIP's central directory in place, and carried-media reads
    // seek into it by offset. None of that survives a content:// Uri. So
    // the tree is used as a LOCATION CHOOSER only - the system UI picks the
    // folder, and the existing MANAGE_EXTERNAL_STORAGE grant is what
    // actually opens it.
    //
    // When no real path exists behind the choice (Drive and other document
    // providers), the folder is handed over as the document at the top of
    // its tree (pickedItem), never papered over as a path: the caller says
    // whether it can work through one - outputs poured in, files opened
    // from it - and what cannot (a relink) is told the folder has no path.
    private fun pickProjectFolder(initialDirectory: String?, result: MethodChannel.Result) {
        // REFUSE a second pick rather than replacing the waiter. Replacing it
        // does not cancel the activity already on screen, and nothing ties a
        // result to its request - so picker #1's answer would be handed to
        // picker #2's caller and picker #2's own answer dropped. The user
        // would receive the folder they chose in the OTHER dialog.
        if (pendingPickResult != null) {
            result.success(mapOf("status" to "cancelled"))
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            // Open where the app lives rather than at "Internal storage".
            // Without this the user re-walks Internal storage > Documents >
            // Anicel on every save - a straight regression against the in-app
            // browser, which started at the app documents home.
            initialUriFor(initialDirectory)?.let {
                putExtra(android.provider.DocumentsContract.EXTRA_INITIAL_URI, it)
            }
        }
        launch(intent, folderPickRequestCode, result)
    }

    // PICK-5: files, by REAL PATH.
    //
    // file_selector reaches ACTION_OPEN_DOCUMENT too, but then copies the
    // document into getCacheDir() and returns the copy's path (its
    // FileUtils.getPathFromCopyOfFileFromUri, with deleteOnExit on the
    // directory). A media asset imported "by reference" therefore pointed at
    // a temporary duplicate that the next cache sweep removes - the original
    // was never referenced at all.
    //
    // This resolves the document Uri to the real file the way the folder
    // path already does, so a reference is a reference. MANAGE_EXTERNAL_STORAGE
    // is what makes that path readable afterwards.
    //
    // PICK-7: a document with no filesystem path behind it (Drive) is no
    // longer dropped. It comes back as its URI with the provider's name and
    // size, and Dart decides: a project opens it through a working copy, a
    // caller that needs a real file says why it cannot.
    private fun pickFiles(
        mimeTypes: List<String>,
        allowMultiple: Boolean,
        result: MethodChannel.Result,
    ) {
        if (pendingPickResult != null) {
            result.success(mapOf("status" to "cancelled"))
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // WRITE as well: a project opened from a document with no path
            // is saved back into it (PICK-7).
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
            // A single "*/*" with no EXTRA_MIME_TYPES is the "everything"
            // spelling; DocumentsUI greys out every file when the extra is
            // present but empty.
            type = if (mimeTypes.size == 1) mimeTypes.first() else "*/*"
            if (mimeTypes.size > 1) {
                putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
            }
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
        }
        launch(intent, filePickRequestCode, result)
    }

    // PICK-6: hands a finished file to the user's chosen location.
    //
    // Same contract as the Apple runners even though Android could hand back
    // a destination first: Dart writes into the app container and asks for
    // the file to be PLACED. One contract means Dart never learns that one
    // platform gives a file and another gives a path.
    //
    // ACTION_CREATE_DOCUMENT creates an empty document at the chosen spot;
    // the bytes are moved onto it below, through the real path, because the
    // save stack rewrites a ZIP in place and no content:// stream survives
    // that. Where the document has no real path (PICK-7) they are poured
    // into it through the provider instead.
    private var pendingExportSource: String? = null

    private fun exportFile(
        sourcePath: String?,
        suggestedName: String?,
        result: MethodChannel.Result,
    ) {
        if (sourcePath.isNullOrEmpty()) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        if (pendingPickResult != null) {
            result.success(mapOf("status" to "cancelled"))
            return
        }
        pendingPickResult = result
        pendingExportSource = sourcePath
        // The window makes the document as its name's own type
        // (typeOfFileNamed). H112 (the Galaxy Tab): told "any bytes" for
        // every file, a provider takes the WHOLE name for the name - "1.png"
        // beside a 1.png became "1.png (1)" - and greys out the real 1.png
        // in the list, a file of another type.
        //
        // The project's own type is not one the system knows, and an unknown
        // type makes some providers refuse to create at all - so a name
        // whose extension the table lacks is made as any bytes, as every
        // name was.
        val title = suggestedName ?: java.io.File(sourcePath).name
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = typeOfFileNamed(title)
            putExtra(Intent.EXTRA_TITLE, title)
        }
        launch(intent, exportRequestCode, result)
    }

    // Moves the staged bytes onto the document the user just created, and
    // reports the real path the save stack will keep writing to.
    //
    // Off the main thread: a project is hundreds of megabytes, and a copy
    // that long on the main thread is the system's "not responding". The
    // channel is answered back on the main thread.
    private fun finishExport(waiting: MethodChannel.Result, uri: Uri?) {
        val source = pendingExportSource
        pendingExportSource = null
        if (uri == null || source == null) {
            waiting.success(mapOf("status" to "cancelled"))
            return
        }
        takePersistable(uri, writable = true)
        // The real path is the save stack's road: it rewrites the file in
        // place, and only a caller that goes on saving there needs it. Dart
        // asks that caller for All-Files access before this window opens
        // (folder_pick_flow.dart, exportFileForUser). A file that is handed
        // over and never written again arrives here without the grant, and
        // a path that cannot be written through is no place to put it: it
        // is poured into the document the window made, which asks none.
        val path = if (isAllFilesAccessGranted()) {
            realPathFor(uri, isTree = false)
        } else {
            null
        }
        Thread {
            val answer = if (path != null) {
                placeAtPath(source, path)
            } else {
                placeInDocument(source, uri)
            }
            answerOnMain(waiting, answer)
        }.start()
    }

    private fun placeAtPath(source: String, path: String): Map<String, Any?> {
        val moved = try {
            // copy+delete rather than renameTo: the container and the
            // destination can be different volumes, and renameTo answers
            // false there instead of throwing.
            java.io.File(source).copyTo(java.io.File(path), overwrite = true)
            java.io.File(source).delete()
            true
        } catch (_: Exception) {
            false
        }
        if (!moved) {
            return mapOf("status" to "unavailable")
        }
        return mapOf(
            "status" to "granted",
            "items" to listOf(mapOf("path" to path, "bookmark" to null)),
        )
    }

    // PICK-7: a created document with no filesystem path behind it (Drive).
    // The staged bytes are POURED into it through the provider, and the
    // staged file STAYS where it is: Dart decides whether it becomes this
    // document's working copy (Save As keeps saving there) or goes (an
    // export never writes again).
    private fun placeInDocument(source: String, uri: Uri): Map<String, Any?> {
        return try {
            pourIntoDocument(uri, java.io.File(source), source)
            mapOf("status" to "granted", "items" to listOf(documentItem(uri)))
        } catch (error: Exception) {
            mapOf("status" to "refused", "error" to describe(error))
        } finally {
            transfers.remove(source)
        }
    }

    // PICK-7: bytes moving between the app and a document with no
    // filesystem path, by the local path they come from or go to - the
    // count Dart polls for its progress line (`documentTransferred`).
    private val transfers = ConcurrentHashMap<String, Long>()

    // The copies Dart asked to stop, by destination path.
    private val cancelledTransfers: MutableSet<String> =
        Collections.newSetFromMap(ConcurrentHashMap<String, Boolean>())

    private val mainThread = Handler(Looper.getMainLooper())

    private fun answerOnMain(result: MethodChannel.Result, answer: Map<String, Any?>) {
        mainThread.post { result.success(answer) }
    }

    private fun describe(error: Exception): String =
        error.message ?: error.javaClass.simpleName

    // PICK-7: brings a document with no filesystem path into the app - the
    // working copy a project from Drive is opened and saved in. It lands in
    // a `.part` beside the destination and takes the name only when whole,
    // so a copy cut short never stands under it.
    private fun copyDocument(
        uri: String?,
        destinationPath: String?,
        result: MethodChannel.Result,
    ) {
        if (uri.isNullOrEmpty() || destinationPath.isNullOrEmpty()) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        cancelledTransfers.remove(destinationPath)
        transfers[destinationPath] = 0L
        Thread {
            val part = java.io.File("$destinationPath.part")
            val answer = try {
                val input = contentResolver.openInputStream(Uri.parse(uri))
                    ?: throw java.io.FileNotFoundException(uri)
                input.use { stream ->
                    java.io.FileOutputStream(part).use { output ->
                        pour(stream, output, destinationPath)
                    }
                }
                when {
                    cancelledTransfers.contains(destinationPath) ->
                        mapOf("status" to "cancelled")
                    part.renameTo(java.io.File(destinationPath)) ->
                        mapOf("status" to "granted", "items" to listOf(mapOf("path" to destinationPath)))
                    else -> mapOf("status" to "unavailable", "error" to "rename")
                }
            } catch (error: Exception) {
                if (cancelledTransfers.contains(destinationPath)) {
                    mapOf("status" to "cancelled")
                } else {
                    mapOf("status" to "unavailable", "error" to describe(error))
                }
            } finally {
                // Gone already when the rename took it.
                part.delete()
                transfers.remove(destinationPath)
                cancelledTransfers.remove(destinationPath)
            }
            answerOnMain(result, answer)
        }.start()
    }

    // PICK-7: hands a saved working copy back to its document, whole.
    private fun writeDocument(
        uri: String?,
        sourcePath: String?,
        result: MethodChannel.Result,
    ) {
        if (uri.isNullOrEmpty() || sourcePath.isNullOrEmpty()) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        transfers[sourcePath] = 0L
        Thread {
            val document = Uri.parse(uri)
            val answer = try {
                pourIntoDocument(document, java.io.File(sourcePath), sourcePath)
                mapOf("status" to "granted", "items" to listOf(documentItem(document)))
            } catch (error: Exception) {
                mapOf("status" to "refused", "error" to describe(error))
            } finally {
                transfers.remove(sourcePath)
            }
            answerOnMain(result, answer)
        }.start()
    }

    // PICK-7 (유저 2026-09-27: 「통째로 다시쓸수밖에 없는건가?
    // 증분저장못하고」): hands back only the spans of a working copy its save
    // wrote, over the document where they stand. "granted" once all of it
    // is in; "unavailable" with nothing written - the provider will not
    // open the document to be written in place, or it is not the copy as it
    // stood before the save (its length or its last bytes differ: written
    // elsewhere since); "torn" when the writing began and did not finish.
    // Dart pours the whole file on anything but "granted".
    private fun writeDocumentSpans(
        uri: String?,
        sourcePath: String?,
        splice: DocumentSplice?,
        result: MethodChannel.Result,
    ) {
        if (uri.isNullOrEmpty() || sourcePath.isNullOrEmpty() || splice == null) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        transfers[sourcePath] = 0L
        Thread {
            val document = Uri.parse(uri)
            val answer = try {
                spliceIntoDocument(document, java.io.File(sourcePath), splice, sourcePath)
            } catch (error: Exception) {
                mapOf("status" to "unavailable", "error" to describe(error))
            } finally {
                transfers.remove(sourcePath)
            }
            answerOnMain(result, answer)
        }.start()
    }

    private fun spliceIntoDocument(
        uri: Uri,
        source: java.io.File,
        splice: DocumentSplice,
        key: String,
    ): Map<String, Any?> {
        val descriptor = contentResolver.openFileDescriptor(uri, "rw")
            ?: return mapOf("status" to "unavailable", "error" to "rw")
        descriptor.use {
            val fd = it.fileDescriptor
            val standing = Os.fstat(fd)
            if (!android.system.OsConstants.S_ISREG(standing.st_mode) ||
                standing.st_size != splice.expectedLength ||
                !endsWith(fd, standing.st_size, splice.expectedTail)
            ) {
                return mapOf("status" to "unavailable", "error" to "changed")
            }
            try {
                java.io.RandomAccessFile(source, "r").use { input ->
                    writeSpans(input, fd, splice.spans, key)
                }
                Os.ftruncate(fd, splice.length)
            } catch (error: Exception) {
                return mapOf("status" to "torn", "error" to describe(error))
            }
        }
        return mapOf("status" to "granted", "items" to listOf(documentItem(uri)))
    }

    // Whether the [length] bytes behind [fd] end in [tail].
    private fun endsWith(fd: java.io.FileDescriptor, length: Long, tail: ByteArray): Boolean {
        if (tail.size > length) {
            return false
        }
        val read = ByteArray(tail.size)
        var done = 0
        while (done < read.size) {
            val got = Os.pread(fd, read, done, read.size - done, length - tail.size + done)
            if (got <= 0) {
                return false
            }
            done += got
        }
        return read.contentEquals(tail)
    }

    // Copies each `[start, end)` of [spans] (flat: start, end, start, end
    // ...) from [input] to the same place behind [fd], a megabyte at a time,
    // counting what has moved into [transfers] under [key].
    private fun writeSpans(
        input: java.io.RandomAccessFile,
        fd: java.io.FileDescriptor,
        spans: LongArray,
        key: String,
    ) {
        val buffer = ByteArray(1 shl 20)
        var moved = 0L
        for (at in spans.indices step 2) {
            var position = spans[at]
            val end = spans[at + 1]
            input.seek(position)
            while (position < end) {
                val read = input.read(buffer, 0, minOf(buffer.size.toLong(), end - position).toInt())
                if (read < 0) {
                    throw java.io.EOFException("source ends at $position")
                }
                var written = 0
                while (written < read) {
                    val took = Os.pwrite(fd, buffer, written, read - written, position + written)
                    if (took <= 0) {
                        throw IOException("the document took nothing at ${position + written}")
                    }
                    written += took
                }
                position += read
                moved += read
                transfers[key] = moved
            }
        }
    }

    // What `writeDocumentSpans` is handed: the spans to copy, the length the
    // document ends at, and the length and last bytes it must hold first.
    class DocumentSplice(
        val spans: LongArray,
        val length: Long,
        val expectedLength: Long,
        val expectedTail: ByteArray,
    ) {
        companion object {
            fun of(call: io.flutter.plugin.common.MethodCall): DocumentSplice? {
                val listed = call.argument<List<Any?>>("spans") ?: return null
                val spans = LongArray(listed.size)
                for ((at, value) in listed.withIndex()) {
                    spans[at] = (value as? Number)?.toLong() ?: return null
                }
                return DocumentSplice(
                    spans,
                    call.argument<Number>("length")?.toLong() ?: return null,
                    call.argument<Number>("expectedLength")?.toLong() ?: return null,
                    call.argument<ByteArray>("expectedTail") ?: return null,
                )
            }
        }
    }

    // Replaces a document's content with [source]'s bytes.
    //
    // "wt" first: plain "w" does not truncate on every provider, and a
    // shorter file written over a longer one keeps the old tail - for a
    // ZIP, the OLD central directory at the very end, which is the first
    // thing a reader finds. The length is cut to what was written as well,
    // wherever the descriptor has one; a provider that streams through a
    // pipe has none, and takes what arrived.
    private fun pourIntoDocument(uri: Uri, source: java.io.File, key: String) {
        val descriptor = openForReplacing(uri)
        try {
            // Not closed on its own: the descriptor below owns the fd, and
            // the length is cut after the last byte.
            val output = java.io.FileOutputStream(descriptor.fileDescriptor)
            val written = java.io.FileInputStream(source).use { input ->
                pour(input, output, key)
            }
            output.flush()
            try {
                android.system.Os.ftruncate(descriptor.fileDescriptor, written)
            } catch (_: Exception) {
                // A pipe has no length to cut.
            }
        } finally {
            descriptor.close()
        }
    }

    private fun openForReplacing(uri: Uri): android.os.ParcelFileDescriptor {
        var refusal: Exception? = null
        for (mode in listOf("wt", "w")) {
            try {
                contentResolver.openFileDescriptor(uri, mode)?.let { return it }
            } catch (error: Exception) {
                refusal = error
            }
        }
        throw refusal ?: java.io.FileNotFoundException(uri.toString())
    }

    // Copies [input] into [output] a megabyte at a time, counting what has
    // moved into [transfers] under [key], and stops at a cancel.
    private fun pour(
        input: java.io.InputStream,
        output: java.io.OutputStream,
        key: String,
    ): Long {
        val buffer = ByteArray(1 shl 20)
        var moved = 0L
        while (!cancelledTransfers.contains(key)) {
            val read = input.read(buffer)
            if (read < 0) {
                break
            }
            output.write(buffer, 0, read)
            moved += read
            transfers[key] = moved
        }
        return moved
    }

    // A document with no filesystem path, as Dart receives it: the URI the
    // provider answers to, and the name and size it gives. Either may be
    // missing - a provider is not obliged to say.
    private fun renamedDocument(uri: Uri, name: String): Map<String, Any?> {
        val renamed = try {
            DocumentsContract.renameDocument(contentResolver, uri, name)
        } catch (_: Exception) {
            null
        } ?: return mapOf("status" to "unavailable")
        takePersistable(renamed, writable = true)
        return mapOf("status" to "granted", "items" to listOf(documentItem(renamed)))
    }

    private fun documentItem(uri: Uri): Map<String, Any?> {
        var name: String? = null
        var size: Long? = null
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    name = cursor.getString(0)
                    if (!cursor.isNull(1)) {
                        size = cursor.getLong(1)
                    }
                }
            }
        } catch (_: Exception) {
            // A provider that will not answer a query still hands out bytes.
        }
        return mapOf("uri" to uri.toString(), "name" to name, "size" to size)
    }

    private fun launch(intent: Intent, requestCode: Int, result: MethodChannel.Result) {
        try {
            startActivityForResult(intent, requestCode)
        } catch (_: Exception) {
            pendingPickResult = null
            result.success(mapOf("status" to "unavailable"))
        }
    }

    // Turns a real path back into the document Uri DocumentsUI accepts as a
    // starting point. Null when the path is not on primary storage, in which
    // case the picker opens where it last was.
    private fun initialUriFor(path: String?): Uri? {
        if (path.isNullOrEmpty()) {
            return null
        }
        val root = Environment.getExternalStorageDirectory()?.absolutePath ?: return null
        val normalized = path.replace('\\', '/').trimEnd('/')
        if (!normalized.startsWith(root)) {
            return null
        }
        val relative = normalized.removePrefix(root).trimStart('/')
        return try {
            android.provider.DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents",
                "primary:$relative",
            )
        } catch (_: Exception) {
            null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        // MUST come first: FlutterActivity forwards activity results to the
        // plugin delegate here, and every plugin that opens an activity -
        // file_selector above all - stops returning if this is shadowed.
        super.onActivityResult(requestCode, resultCode, data)
        val isFolder = requestCode == folderPickRequestCode
        val isFile = requestCode == filePickRequestCode
        val isExport = requestCode == exportRequestCode
        if (!isFolder && !isFile && !isExport) {
            return
        }
        val waiting = pendingPickResult
        pendingPickResult = null
        if (waiting == null) {
            return
        }
        if (isExport) {
            finishExport(waiting, if (resultCode == RESULT_OK) data?.data else null)
            return
        }
        val uris = if (resultCode == RESULT_OK && data != null) {
            if (isFolder) listOfNotNull(data.data) else documentUris(data)
        } else {
            emptyList()
        }
        if (uris.isEmpty()) {
            waiting.success(mapOf("status" to "cancelled"))
            return
        }
        val items = uris.mapNotNull { pickedItem(it, isFolder) }
        if (items.isEmpty()) {
            waiting.success(mapOf("status" to "noFilesystemPath"))
        } else {
            waiting.success(mapOf("status" to "granted", "items" to items))
        }
    }

    // One picked document as Dart takes it (FolderPicker.itemGrant): its
    // real path where one is behind it, else - PICK-7 - the document. Null
    // for a folder with no path. What another app hands over is said the
    // same way (hand).
    private fun pickedItem(uri: Uri, isFolder: Boolean): Map<String, Any?>? {
        takePersistable(uri, writable = true)
        // No bookmark: an Android path is durable on its own, which is
        // exactly what the Apple runners have to mint a token for.
        val path = realPathFor(uri, isFolder)
        if (path != null) {
            return mapOf("path" to path, "bookmark" to null)
        }
        // PICK-7: a FILE with no path behind it is still a file the
        // provider reads and writes - handed over as the document. A folder
        // with none (a Drive folder) is handed over as the document at the
        // top of its tree: documents are made in it and its files are read
        // through it (handing-many-outputs-to-a-drive-folder-is-refused-on-
        // android). ↩️A folder was null here - "nothing works through a
        // tree yet" - and Dart said the folder had no path.
        return documentItem(if (isFolder) topOfTree(uri) else uri)
    }

    // The document at the top of [tree]: the one its children are asked of
    // and made in. A tree's own Uri is not a document.
    private fun topOfTree(tree: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )

    // A folder document's children: the document each is, its name, its
    // size, and whether it is a folder. Empty where the provider will not
    // say.
    private data class Child(
        val uri: Uri,
        val name: String,
        val size: Long?,
        val isFolder: Boolean,
    )

    private fun childrenOf(folder: Uri): List<Child> {
        val listing = DocumentsContract.buildChildDocumentsUriUsingTree(
            folder,
            DocumentsContract.getDocumentId(folder),
        )
        val children = mutableListOf<Child>()
        contentResolver.query(
            listing,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            ),
            null,
            null,
            null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0) ?: continue
                children.add(
                    Child(
                        uri = DocumentsContract.buildDocumentUriUsingTree(folder, id),
                        name = cursor.getString(1) ?: continue,
                        size = if (cursor.isNull(2)) null else cursor.getLong(2),
                        isFolder = cursor.getString(3) ==
                            DocumentsContract.Document.MIME_TYPE_DIR,
                    ),
                )
            }
        }
        return children
    }

    // The document called [name] in [folder] - the one standing there, as a
    // file moved into a folder replaces the file of its name and joins the
    // folder of its name (move_into_folder.dart), or one made there. Refused
    // where a folder stands for a file or a file for a folder, as a move is.
    private fun documentIn(folder: Uri, name: String, isFolder: Boolean): Map<String, Any?> {
        return try {
            val standing = childrenOf(folder).firstOrNull { it.name == name }
            val document = when {
                standing == null -> DocumentsContract.createDocument(
                    contentResolver,
                    folder,
                    if (isFolder) {
                        DocumentsContract.Document.MIME_TYPE_DIR
                    } else {
                        typeOfFileNamed(name)
                    },
                    name,
                )
                standing.isFolder == isFolder -> standing.uri
                else -> null
            } ?: return mapOf("status" to "refused", "error" to name)
            mapOf("status" to "granted", "items" to listOf(documentItem(document)))
        } catch (error: Exception) {
            mapOf("status" to "refused", "error" to describe(error))
        }
    }

    // The files directly in [folder] - a folder in it brings nothing, as a
    // folder on a disk opens (H93-Q1).
    private fun documentsIn(folder: Uri): Map<String, Any?> {
        return try {
            val files = childrenOf(folder).filter { !it.isFolder }.map {
                mapOf("uri" to it.uri.toString(), "name" to it.name, "size" to it.size)
            }
            mapOf("status" to "granted", "items" to files)
        } catch (error: Exception) {
            mapOf("status" to "unavailable", "error" to describe(error))
        }
    }

    // Several documents answer in getClipData - a multi-select pick, and a
    // share, whose streams Android moves there so its grant reaches them;
    // one answers in getData - a single pick, a VIEW. Reading only the
    // latter silently imported one file out of ten.
    private fun documentUris(data: Intent): List<Uri> {
        val clip = data.clipData ?: return listOfNotNull(data.data)
        return (0 until clip.itemCount).mapNotNull { clip.getItemAt(it)?.uri }
    }

    // Keep the grant across restarts. A document with no filesystem path
    // (PICK-7) is reopened from Recents through its URI, and this grant is
    // what lets the next launch read it and save back into it. It is not,
    // as an earlier comment here claimed, shown to the user anywhere in
    // Settings.
    //
    // Read AND write where the provider gave both; read alone where it
    // did not - persisting a flag the grant does not carry throws.
    private fun takePersistable(uri: Uri, writable: Boolean) {
        val read = Intent.FLAG_GRANT_READ_URI_PERMISSION
        val attempts = if (writable) {
            listOf(read or Intent.FLAG_GRANT_WRITE_URI_PERMISSION, read)
        } else {
            listOf(read)
        }
        for (flags in attempts) {
            try {
                contentResolver.takePersistableUriPermission(uri, flags)
                return
            } catch (_: Exception) {
                // Not every provider offers a persistable grant.
            }
        }
    }

    // Resolves a SAF Uri to a filesystem path, or null when none exists.
    // [isTree] tells the two shapes apart: a tree from
    // ACTION_OPEN_DOCUMENT_TREE must land on a directory, a document from
    // ACTION_OPEN_DOCUMENT on a file. The id lives under a different accessor
    // for each, and reading the wrong one throws.
    //
    // A document id looks like "<volume>:<relative>". The volume is asked of
    // the SYSTEM rather than guessed, because guessing gets three cases
    // wrong:
    //
    //   "primary"  internal shared storage.
    //   "home"     the Documents root that AOSP's ExternalStorageProvider
    //              registers on API 24-29 - which is where this app's own
    //              default project home lives, so refusing it meant refusing
    //              Documents/Anicel on every device below Android 11.
    //   <fs-uuid>  an SD card or USB volume. StorageManager knows its mount
    //              point, and MANAGE_EXTERNAL_STORAGE opens it, so calling
    //              these "unresolvable" sent Galaxy Tab users with a microSD
    //              card to the cloud-sync advice for storage that works.
    //
    // A Drive or Dropbox provider does not use this authority at all, and
    // that is the case that genuinely has no path.
    private fun realPathFor(uri: Uri, isTree: Boolean): String? {
        // A file: URI is a path already - what an app old enough to share
        // one hands over (hand). No picker answers with one.
        if (uri.scheme == ContentResolver.SCHEME_FILE) {
            return if (isTree) null else uri.path?.let { existingFile(it) }
        }
        if (uri.authority != "com.android.externalstorage.documents") {
            return if (isTree) null else sharedStoragePathFor(uri)
        }
        val documentId = try {
            if (isTree) {
                android.provider.DocumentsContract.getTreeDocumentId(uri)
            } else {
                android.provider.DocumentsContract.getDocumentId(uri)
            }
        } catch (_: Exception) {
            return null
        }
        val separator = documentId.indexOf(':')
        if (separator < 0) {
            return null
        }
        val volume = documentId.substring(0, separator)
        val relative = documentId.substring(separator + 1)
        val root = rootForVolume(volume) ?: return null
        val resolved = if (relative.isEmpty()) root else java.io.File(root, relative)
        // The grant is what makes this readable; if it is missing the probe
        // fails here rather than at save (or at first decode) time.
        val matches = if (isTree) resolved.isDirectory else resolved.isFile
        return if (matches) resolved.absolutePath else null
    }

    // PICK-7: a file on shared storage that the picker handed out through
    // ANOTHER provider. The picker's Recent, Downloads and category tabs
    // answer through the downloads and media providers rather than through
    // "internal storage", so a file in the tablet's own storage came back
    // as "no folder path" - the Drive notice, for a local file (유저
    // 2026-09-27, Galaxy Tab: 「로컬에 있는파일 열려고해도 같은메시지뜨고
    // 안열려」). MediaStore knows where those files live, and the All-Files
    // grant opens the path - no copy, and saves stay incremental.
    //
    // Asked of the document's own provider (MediaStore.getMediaUri) rather
    // than read out of its ids, which are private to it. A provider with no
    // file behind the document (Drive) cannot answer, and that document
    // goes on as one (documentItem).
    //
    // The downloads provider is the one whose ids are read: a file the
    // picker's Downloads tab handed out as "msf:<id>" - the id of its
    // MediaStore Files row, whose "_data" was the file under Download/ -
    // came in as a copy through getMediaUri, with no Link (검증/메인PC
    // 2026-12-13, Galaxy Tab: the same file picked through the tablet's own
    // storage came in by its path). A bare number is a DownloadManager row,
    // asked of the public downloads table; an id neither answers goes on to
    // getMediaUri as before. ⚠️Not yet measured on the tablet.
    private fun sharedStoragePathFor(uri: Uri): String? {
        val documentId = try {
            DocumentsContract.getDocumentId(uri)
        } catch (_: Exception) {
            return null
        }
        if (uri.authority == "com.android.providers.downloads.documents") {
            if (documentId.startsWith("raw:")) {
                return existingFile(documentId.removePrefix("raw:"))
            }
            dataPathOf(downloadsRowFor(documentId))?.let { return it }
        }
        return dataPathOf(mediaUriFor(uri))
    }

    // The row a downloads-provider document id points at: "msf:<id>" is a
    // MediaStore Files row, a bare number a DownloadManager one. Null for an
    // id of any other shape.
    private fun downloadsRowFor(documentId: String): Uri? {
        val (table, id) = if (documentId.startsWith("msf:")) {
            MediaStore.Files.getContentUri("external") to
                documentId.removePrefix("msf:")
        } else {
            Uri.parse("content://downloads/public_downloads") to documentId
        }
        return id.toLongOrNull()?.let { ContentUris.withAppendedId(table, it) }
    }

    // The file a content row names, when it is there.
    private fun dataPathOf(row: Uri?): String? {
        row ?: return null
        val path = try {
            // "_data" by name: the constant is deprecated for writing, and
            // reading it is exactly what All-Files access is for.
            contentResolver.query(row, arrayOf("_data"), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        } catch (_: Exception) {
            null
        }
        return path?.let { existingFile(it) }
    }

    private fun mediaUriFor(uri: Uri): Uri? {
        return try {
            MediaStore.getMediaUri(this, uri)
        } catch (_: Exception) {
            null
        }
    }

    private fun existingFile(path: String): String? {
        val file = java.io.File(path)
        return if (file.isFile) file.absolutePath else null
    }

    private fun rootForVolume(volume: String): java.io.File? {
        if (volume.equals("primary", ignoreCase = true)) {
            return Environment.getExternalStorageDirectory()
        }
        if (volume.equals("home", ignoreCase = true)) {
            return Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOCUMENTS
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val storage = getSystemService(android.os.storage.StorageManager::class.java)
            val match = storage?.storageVolumes?.firstOrNull {
                it.uuid?.equals(volume, ignoreCase = true) == true
            }
            return match?.directory
        }
        return null
    }

    private fun isMicrophoneGranted(): Boolean {
        return checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    // Answers true/false AFTER the user has spoken - an already-granted
    // device answers immediately.
    private fun requestMicrophone(result: MethodChannel.Result) {
        if (isMicrophoneGranted()) {
            result.success(true)
            return
        }
        // A second tap while the dialog is up: answer the stale waiter
        // rather than leaking it.
        pendingMicResult?.success(false)
        pendingMicResult = result
        requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 4802)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4802) {
            pendingMicResult?.success(
                grantResults.isNotEmpty() &&
                    grantResults[0] ==
                        android.content.pm.PackageManager.PERMISSION_GRANTED
            )
            pendingMicResult = null
        }
    }

    private fun isAllFilesAccessGranted(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            // Pre-R shared storage is reachable with the legacy WRITE
            // permission; the app targets modern tablets, so the simple
            // answer keeps the channel honest.
            checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // The system settings screen with this app preselected; falls
            // back to the generic list when the direct route is missing.
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:$packageName"),
                    )
                )
            } catch (_: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        } else {
            requestPermissions(
                arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE),
                4801,
            )
        }
    }

    private fun appDocumentsPath(): String {
        // The PUBLIC Documents folder - a location every file manager
        // shows (the spec's 앱 문서 폴더). Falls back to the app's own
        // external dir when the public one is unavailable.
        val documents =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
        val base = if (documents != null && (documents.exists() || documents.mkdirs())) {
            documents
        } else {
            getExternalFilesDir(null) ?: filesDir
        }
        return "${base.absolutePath}/Anicel"
    }

    // engine-fonts-held-twice (유저 11-22, Q1 「글꼴을 압축 없이 두고 둘 다
    // 비춰 쓴다」): where each of the bundle's [keys] lies stored in the APK
    // - the file, the start and the length the AssetManager itself gives -
    // so the GPU engine maps the same pages Flutter maps (EngineFaces). Null
    // for one the APK holds compressed: openFd refuses it.
    private fun bundledFiles(keys: List<String>): List<Map<String, Any>?> {
        val loader = FlutterInjector.instance().flutterLoader()
        return keys.map { key ->
            try {
                assets.openFd(loader.getLookupKeyForAsset(key)).use { lies ->
                    mapOf(
                        "path" to Os.readlink(
                            "/proc/self/fd/${lies.parcelFileDescriptor.fd}",
                        ),
                        "offset" to lies.startOffset,
                        "length" to lies.length,
                    )
                }
            } catch (_: IOException) {
                null
            } catch (_: ErrnoException) {
                null
            }
        }
    }
}
