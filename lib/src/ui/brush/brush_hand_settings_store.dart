import '../../services/persistence/versioned_settings_file.dart';

import '../../models/brush_hand_settings.dart';
import '../../models/brush_preset_id.dart';
export '../../models/brush_hand_settings.dart' show BrushHandSettings;
import '../../services/persistence/app_support_path.dart';
import 'brush_tool_state.dart' show CanvasTool;

/// Where the bank files what [tool] set on [preset].
///
/// The BRUSH tool files under the preset's own id — the key exports carry
/// (`_handSettingsToCarry` in the workspace), so a brush file still takes
/// what the hand set on it to the other side. The ERASER files under its
/// own name: each paint tool keeps its own settings (R11-④), and a size set
/// while erasing must not come back the next time that brush is picked to
/// draw with — which one key shared by both tools would do.
///
/// ⚠️Beside the store rather than in the workspace because a bank a public
/// release saved is read back by it (`publicSettingsKinds`): a key spelled
/// another way later finds none of what that release's hand set.
String brushHandKey(CanvasTool tool, BrushPresetId preset) =>
    tool == CanvasTool.brush ? preset.value : '${tool.name}:${preset.value}';

/// Where [BrushHandSettings] lives BETWEEN sessions.
///
/// ⛔Not in the preset file. 유저 답 (Q-brush-store, 2번 변형): 「앱 안에서는 앱
/// 저장소에 두되 내보낼 때는 브러시 파일에 쓴다」 — the Photoshop/CSP shape. A
/// slider drag must not rewrite a document on disk, and a brush someone shares
/// should still carry the size they were using when they shared it.
///
/// ⛔Not in `PaintToolStateNotifier`'s bank either ([[tool-parameter-round]]
/// TP1): that one saves and restores a whole state, so every new field
/// silently resets when it is not in the snapshot.
///
/// ⚠️The axis is the PRESET id — and, for the eraser, the tool as well
/// ([brushHandKey]): each paint tool keeps its own settings
/// (R11-④), so one preset held by both tools is two memories. Keying by the
/// tool ALONE would give two brushes one memory, which is why it is not that.
class BrushHandSettingsStore {
  BrushHandSettingsStore({String? filePath})
    : filePath = filePath ?? defaultBrushHandSettingsFilePath();

  final String filePath;

  /// ⚠️Sandboxed under `FLUTTER_TEST`: the workspace builds this store
  /// itself, so every widget test that picks a brush reaches it through the
  /// production wiring — and would read and write the developer's own bank
  /// without the redirect.
  static String defaultBrushHandSettingsFilePath() =>
      testRedirectedAppSettingsPath(
        'brush_hand_settings.json',
        sandbox: 'brush-hand-settings',
      );

  static const int version = 1;

  /// What the hand left on each brush, by key; empty when missing/corrupt/
  /// newer — a brush with no entry reads what is baked into its own file,
  /// which is the other half of the user's answer.
  Future<Map<String, BrushHandSettings>> load() async =>
      await loadVersionedSettings(
        filePath: filePath,
        version: version,
        // ⚠️The bank's shape is shared with the exported brush file — the
        // same map in both homes, so a fourth value cannot land in one
        // spelling and miss the other.
        fromJson: (json) => brushHandSettingsBankFromJson(
          json['brushes'] as Map<String, dynamic>?,
        ),
      ) ??
      const {};

  /// Writes the bank — SYNCHRONOUSLY, so saves land in the order they are
  /// asked.
  ///
  /// 🔬F-181 (2026-09-27): two unawaited ASYNC saves raced. A debounced save
  /// of the old bank, started just before a library reset, finished AFTER
  /// the reset's save of the emptied one and put the forgotten values back
  /// on disk — `writeAsString` promises nothing about the order two writes
  /// to one file finish in. A synchronous write cannot be overtaken, and the
  /// bank is a few hundred bytes written once a slider settles (the
  /// workspace debounces it), far below a frame. ⛔Queuing the async writes
  /// instead left a write still open when the next thing touched the file.
  /// (Every settings file's asynchronous writes keep their order now —
  /// [saveVersionedSettings] — and this one stays synchronous for that
  /// last reason.)
  Future<void> save(Map<String, BrushHandSettings> bank) async =>
      saveVersionedSettingsSync(
        filePath: filePath,
        version: version,
        json: {'brushes': brushHandSettingsBankToJson(bank)},
      );
}
