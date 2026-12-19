/// An fx plugin's file (fx spec 2, an-endless-plugin-stalls-the-app-Q4 —
/// 「플러그인을 GPU 커널(WGSL)로」): a zip of the plugin's WGSL and what it
/// says of itself, the one build every device runs on its GPU.
///
/// ↩️Spec 1's file held a WebAssembly module and native builds beside it,
/// and its description was asked of the module; no host here reads one any
/// more (design ①: 「spec 1 파일은 안 읽는다」).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../models/fx_plugin_description.dart';
import '../../native/gpu_fx_plugin.dart';

/// The extension of an fx plugin's file — one of the app's own, named as
/// its others are (`anibrush` · `anipalette`).
const String anicelFxPluginExtension = 'anifx';

/// What an fx plugin's file holds: its WGSL, and its description.
typedef FxPluginBundle = ({String source, FxPluginDescription description});

/// What reading a plugin's file came to: what it holds; or the Anicel it
/// needs, where that is later than any this build reads the plugins of; or
/// neither, where it is no plugin's file.
typedef FxPluginFileRead = ({FxPluginBundle? bundle, String? needs});

const FxPluginFileRead _noPlugin = (bundle: null, needs: null);

/// Where a plugin's file keeps its WGSL.
const String fxPluginSourceEntry = 'plugin.wgsl';

/// Where a plugin's file keeps its description.
const String fxPluginDescriptionEntry = 'plugin.json';

/// [bytes] read as a plugin's file — no plugin's where they are no zip, one
/// without either entry, an entry that is no UTF-8, or a description that
/// is not a whole one ([FxPluginDescription.fromJson]).
///
/// 🗣️유저 2026-12-19 a-plugin-says-which-anicel-it-needs-Q1 「그렇게하자.」
/// (「앱은 자기가 그보다 옛 버전이면 … 이상이 필요합니다라고 말하고 설치하지
/// 않는다」): the Anicel it says it needs is read before the rest of its
/// description and before its WGSL is opened, so what a later one brought is
/// refused by that version's name, and not by a word this build lacks.
FxPluginFileRead readFxPluginBundle(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Object {
    return _noPlugin;
  }
  String? text(String name) {
    final entry = archive.findFile(name)?.readBytes();
    if (entry == null) {
      return null;
    }
    try {
      return utf8.decode(entry);
    } on FormatException {
      return null;
    }
  }

  final source = text(fxPluginSourceEntry);
  final said = text(fxPluginDescriptionEntry);
  if (source == null || said == null) {
    return _noPlugin;
  }
  final Object? json;
  try {
    json = jsonDecode(said);
  } on FormatException {
    return _noPlugin;
  }
  if (FxPluginDescription.anicelNeeded(json) case final needs?) {
    switch (GpuFxPlugin.readsAnicel(needs)) {
      case true:
        break;
      case false:
        return (bundle: null, needs: needs);
      case null:
        return _noPlugin;
    }
  }
  final description = FxPluginDescription.fromJson(json);
  return description == null
      ? _noPlugin
      : (bundle: (source: source, description: description), needs: null);
}
