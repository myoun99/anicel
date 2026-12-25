import 'package:anicel/src/services/persistence/versioned_settings_file.dart'
    show settingsFilesLanded;
import 'package:flutter_test/flutter_test.dart';

import 'poll_until.dart';

/// Waits until every setting changed so far is in its file, as a closing app
/// does ([settingsFilesLanded]): what a widget test waits for after a press
/// that saved one.
///
/// 🚨**A SAVE NEEDS NO FRAME, SO NONE IS DRAWN MEANWHILE** (card
/// the-colour-presets-test-times-out-on-a-busy-machine, 2026-12-25). Waited
/// for by `settleAsync`, each 20 ms of real time costs a frame, and one of
/// the whole app takes 1.4–2.4 s on a busy machine: a save that needs 1.2 s
/// took 5.1, and three runs of five beside others ran out of the minute.
///
/// ⛔Not where a test asks whether a change IS saved as something goes: this
/// saves what still waits for its rest, as the closing app does.
Future<void> untilTheSettingsLand(WidgetTester tester) =>
    tester.runAsync(() => patiently(settingsFilesLanded()));
