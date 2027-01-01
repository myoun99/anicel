import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/key_path.dart' show KeyPathKind;
import 'package:anicel/src/models/key_side.dart' show KeySideKind;
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/effect_layout.dart';
import 'package:anicel/src/models/effect_layouts.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/separable_blend_mode.dart';
import 'package:anicel/src/models/app_fx_preset.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';

/// The names the models own speak every language, and every surface reads
/// them from the string tables.
///
/// 유저 2026-09-15 (blend-mode-names-language-Q1): 「블렌드 모드도 모든 언어로
/// 번역」 — the 07-22 rule (ja localized first, every other language the
/// shared English) reversed for every name a model carries: the three blend
/// lists, the effect kinds and the selection modes.
///
/// ⚠️「Tabled」 is asked of the TABLE with a fallback no word can equal,
/// never as 「differs from English」: French legitimately says Normal,
/// Exclusion and Saturation.
void main() {
  const untabled = '\u0000';
  const translated = [
    AppLanguage.ja,
    AppLanguage.ko,
    AppLanguage.fr,
    AppLanguage.zhHans,
    AppLanguage.zhHant,
  ];
  const separable = SeparableBlendMode.values;
  const selection = SelectionCombineMode.values;
  final blendNames = {
    for (final m in LayerBlendMode.values) m.name,
    for (final m in BrushBlendMode.values) m.name,
    for (final m in separable) m.name,
  };

  for (final language in translated) {
    test('${language.name} tables every blend mode, effect kind, effect '
        'parameter and menu word, selection mode, key side kind, sound '
        'preset and reason '
        'a rasterize waits', () {
      final strings = AppStrings.of(language);
      expect([
        for (final name in blendNames)
          if (strings.blendModeName(name, untabled) == untabled) name,
      ], isEmpty, reason: 'blend modes');
      expect([
        for (final kind in EffectKind.values)
          // An unread kind is never named by its own: its effects go by the
          // word their file gave (LayerEffect.unread).
          if (kind != EffectKind.unread &&
              strings.effectKindName(kind.jsonValue, untabled) == untabled)
            kind.jsonValue,
      ], isEmpty, reason: 'effect kinds');
      // 유저 2026-09-15, F-37-Q1: 「전부 번역 — 레인 이름도 한국어로」 — and a
      // menu's words with them (I-132-Q6). ↩️Unasked until 10-28: a lane
      // name left out fell back to its English, and no test saw it.
      expect([
        for (final kind in EffectKind.values)
          for (final spec in kind.parameters)
            if (strings.effectParameterName(spec.id, untabled) == untabled)
              '${kind.jsonValue}.${spec.id}',
      ], isEmpty, reason: 'effect parameters');
      expect([
        for (final kind in EffectKind.values)
          for (final spec in kind.parameters)
            for (final choice in spec.choices)
              if (strings.effectChoiceName(choice.id, untabled) == untabled)
                '${kind.jsonValue}.${spec.id}.${choice.id}',
      ], isEmpty, reason: 'effect menu words');
      expect([
        for (final kind in EffectKind.values)
          for (final part in effectLayoutOf(kind).parts)
            if (strings.effectPartName(part.id, untabled) == untabled)
              '${kind.jsonValue}.${part.id}',
      ], isEmpty, reason: 'names over effect values that stand together');
      expect([
        for (final word in EffectPartWord.values)
          if (strings.effectPartWord(word.name, untabled) == untabled)
            word.name,
      ], isEmpty, reason: 'names of the values under those');
      expect([
        for (final m in selection)
          if (strings.selectionModeName(m.name, untabled) == untabled) m.name,
      ], isEmpty, reason: 'selection modes');
      expect([
        for (final kind in KeySideKind.values)
          if (strings.keySideKindName(kind.name, untabled) == untabled)
            kind.name,
      ], isEmpty, reason: 'key side kinds');
      expect([
        for (final kind in KeyPathKind.values)
          if (strings.keyPathKindName(kind.name, untabled) == untabled)
            kind.name,
      ], isEmpty, reason: 'key path kinds');
      expect([
        for (final preset in AppFxPreset.values)
          if (strings.appFxPresetName(preset.jsonValue, untabled) == untabled)
            preset.jsonValue,
      ], isEmpty, reason: 'the app\'s own presets');
    });
  }

  test('ja keeps the Clip Studio words the models carried', () {
    // Moved verbatim from `separable_blend_mode_test`,
    // `pass_through_blend_test` and `layer_effect_test` (user rule 07-22:
    // ja follows the PS/CSP Japanese terms), and the seven brush-fidelity
    // added (유저 2026-10-17 Q3) in Clip Studio's own words.
    const ja = AppLanguage.ja;
    expect({for (final m in separable) m: m.labelFor(ja)}, {
      SeparableBlendMode.darken: '比較（暗）',
      SeparableBlendMode.multiply: '乗算',
      SeparableBlendMode.colorBurn: '焼き込みカラー',
      SeparableBlendMode.linearBurn: '焼き込み（リニア）',
      SeparableBlendMode.subtract: '減算',
      SeparableBlendMode.lighten: '比較（明）',
      SeparableBlendMode.screen: 'スクリーン',
      SeparableBlendMode.colorDodge: '覆い焼きカラー',
      SeparableBlendMode.glowDodge: '覆い焼き(発光)',
      SeparableBlendMode.add: '加算',
      SeparableBlendMode.glowAdd: '加算(発光)',
      SeparableBlendMode.overlay: 'オーバーレイ',
      SeparableBlendMode.softLight: 'ソフトライト',
      SeparableBlendMode.hardLight: 'ハードライト',
      SeparableBlendMode.difference: '差の絶対値',
      SeparableBlendMode.vividLight: 'ビビッドライト',
      SeparableBlendMode.linearLight: 'リニアライト',
      SeparableBlendMode.pinLight: 'ピンライト',
      SeparableBlendMode.hardMix: 'ハードミックス',
      SeparableBlendMode.exclusion: '除外',
      SeparableBlendMode.divide: '除算',
    });
    // The heads each list adds, and a shared name read through each list.
    expect(LayerBlendMode.passThrough.labelFor(ja), '通過');
    expect(LayerBlendMode.normal.labelFor(ja), '通常');
    expect(LayerBlendMode.multiply.labelFor(ja), '乗算');
    expect(BrushBlendMode.color.labelFor(ja), '通常');
    expect(BrushBlendMode.behind.labelFor(ja), '背面');
    expect(BrushBlendMode.erase.labelFor(ja), '消去');
    expect(BrushBlendMode.multiply.labelFor(ja), '乗算');
    expect({
      for (final k in EffectKind.values)
        if (k != EffectKind.unread) k: k.labelFor(ja),
    }, {
      EffectKind.brightnessContrast: '輝度＆コントラスト',
      EffectKind.changeColor: '色を変更',
      EffectKind.changeToColor: '他のカラーへ変更',
      EffectKind.arithmetic: 'アリスマチック',
      EffectKind.channelMixer: 'チャンネルミキサー',
      EffectKind.colorBalance: 'カラーバランス',
      EffectKind.colorBalanceHls: 'カラーバランス (HLS)',
      EffectKind.exposure: '露光量',
      EffectKind.gammaPedestalGain: 'ガンマ/ペデスタル/ゲイン',
      EffectKind.hueSaturation: '色相/彩度',
      EffectKind.blackAndWhite: '白黒',
      EffectKind.photoFilter: 'レンズフィルター',
      EffectKind.vibrance: '自然な彩度',
      EffectKind.tritone: 'トライトーン',
      EffectKind.invert: '反転',
      EffectKind.shiftChannels: 'チャンネルシフト',
      EffectKind.minimax: '最大/最小',
      EffectKind.setMatte: 'マット設定',
      EffectKind.leaveColor: '色抜き',
      EffectKind.levels: 'レベル補正',
      EffectKind.curves: 'トーンカーブ',
      EffectKind.gradientMap: 'グラデーションマップ',
      EffectKind.tint: '色かぶり補正',
      EffectKind.bulge: 'バルジ',
      EffectKind.cornerPin: 'コーナーピン',
      EffectKind.displacementMap: 'ディスプレイスメントマップ',
      EffectKind.magnify: 'ズーム',
      EffectKind.meshWarp: 'メッシュワープ',
      EffectKind.mirror: 'ミラー',
      EffectKind.offset: 'オフセット',
      EffectKind.spherize: '球面',
      EffectKind.transform: 'トランスフォーム',
      EffectKind.turbulentDisplace: 'タービュレントディスプレイス',
      EffectKind.twirl: '回転',
      EffectKind.opticsCompensation: 'レンズ補正',
      EffectKind.polarCoordinates: '極座標',
      EffectKind.ripple: '波紋',
      EffectKind.warp: 'ワープ',
      EffectKind.waveWarp: '波形ワープ',
      EffectKind.fill: '塗り',
      EffectKind.focusLines: '集中線',
      EffectKind.speedLines: '流線',
      EffectKind.gradientRamp: 'グラデーション',
      EffectKind.cellPattern: 'セルパターン',
      EffectKind.checkerboard: 'チェッカーボード',
      EffectKind.grid: 'グリッド',
      EffectKind.circle: '円',
      EffectKind.fractalNoise: 'フラクタルノイズ',
      EffectKind.fourColorGradient: '4色グラデーション',
      EffectKind.blur: 'ブラー（ガウス）',
      EffectKind.directionalBlur: 'ブラー（方向）',
      EffectKind.radialBlur: 'ブラー（放射状）',
      EffectKind.cameraLensBlur: 'ブラー（カメラレンズ）',
      EffectKind.fastBoxBlur: '高速ボックスブラー',
      EffectKind.channelBlur: 'ブラー（チャンネル）',
      EffectKind.compoundBlur: 'ブラー（合成）',
      EffectKind.unsharpMask: 'アンシャープマスク',
      EffectKind.median: 'ミディアン',
      EffectKind.sharpen: 'シャープ',
      EffectKind.noise: 'ノイズ',
      EffectKind.simpleChoker: 'チョーク',
      EffectKind.matteChoker: 'マットチョーク',
      EffectKind.dropShadow: 'ドロップシャドウ',
      EffectKind.radialShadow: '放射状シャドウ',
      EffectKind.selectiveColor: '特定色域の選択',
      EffectKind.solidComposite: '単色合成',
      EffectKind.beam: 'レーザー',
      EffectKind.ellipse: '楕円',
      EffectKind.bevelAlpha: 'ベベルアルファ',
      EffectKind.bevelEdges: 'ベベルエッジ',
      EffectKind.colorEmboss: 'カラーエンボス',
      EffectKind.emboss: 'エンボス',
      EffectKind.findEdges: '輪郭検出',
      EffectKind.halftone: 'ハーフトーン',
      EffectKind.mosaic: 'モザイク',
      EffectKind.motionTile: 'モーションタイル',
      EffectKind.glow: 'グロー',
      EffectKind.posterize: 'ポスタリゼーション',
      EffectKind.roughenEdges: 'ラフエッジ',
      EffectKind.texturize: 'テクスチャ',
      EffectKind.threshold: 'しきい値',
      EffectKind.vignette: 'ビネット',
      EffectKind.gradientWipe: 'グラデーションワイプ',
      EffectKind.irisWipe: 'アイリスワイプ',
      EffectKind.linearWipe: 'リニアワイプ',
      EffectKind.radialWipe: '放射状ワイプ',
      EffectKind.venetianBlinds: 'ブラインド',
      EffectKind.colorKey: 'リニアカラーキー',
      EffectKind.lumaKey: 'ルミナンスキー',
      EffectKind.unmult: 'Unmult',
      EffectKind.mask: 'マスク',
      EffectKind.folder: 'フォルダー',
      EffectKind.celNumber: 'セル番号',
      EffectKind.equalizer: 'イコライザー',
      EffectKind.compressor: 'コンプレッサー',
      EffectKind.noiseRemoval: 'ノイズ除去',
      EffectKind.layerColor: 'レイヤーカラー',
      EffectKind.plugin: 'プラグイン',
    });
    // A menu lane's words (I-132-Q6), as AE's Japanese prints them.
    expect(
      [
        for (final choice in colorKeyParameterSpecs.first.choices)
          choice.labelFor(ja),
      ],
      ['キーカラー', 'カラー維持'],
    );
    expect({for (final m in selection) m: m.labelFor(ja)}, {
      SelectionCombineMode.replace: '新規選択',
      SelectionCombineMode.add: '追加選択',
      SelectionCombineMode.subtract: '部分解除',
      SelectionCombineMode.intersect: '選択中',
    });
  });

  test('ko reads Korean through every list', () {
    const ko = AppLanguage.ko;
    // R26 #16 — the user's own words for the selection modes.
    expect({for (final m in selection) m: m.labelFor(ko)}, {
      SelectionCombineMode.replace: '갱신',
      SelectionCombineMode.add: '추가',
      SelectionCombineMode.subtract: '삭제',
      SelectionCombineMode.intersect: '선택중',
    });
    expect(LayerBlendMode.multiply.labelFor(ko), '곱하기');
    expect(LayerBlendMode.passThrough.labelFor(ko), '통과');
    expect(BrushBlendMode.multiply.labelFor(ko), '곱하기');
    expect(BrushBlendMode.behind.labelFor(ko), '배경');
    expect(SeparableBlendMode.multiply.labelFor(ko), '곱하기');
    expect(EffectKind.colorKey.labelFor(ko), '선형 색상 키');
    // I-89 ②: the key window's choices, as the drawing the user chose
    // wrote them (유저 10-10 「B' 두줄 줄마다 세기로 가자」).
    expect({for (final k in KeySideKind.values) k: k.labelFor(ko)}, {
      KeySideKind.linear: '리니어',
      KeySideKind.ease: '천천히',
      KeySideKind.fast: '급하게',
      KeySideKind.auto: '부드럽게',
      KeySideKind.hold: '홀드',
    });
    // anchor-walks-a-path-Q4 (유저 10-21): 「네 칸 — AE 이름 그대로」.
    expect({for (final k in KeyPathKind.values) k: k.labelFor(ko)}, {
      KeyPathKind.linear: '선형',
      KeyPathKind.bezier: '베지어',
      KeyPathKind.continuousBezier: '연속 베지어',
      KeyPathKind.autoBezier: '자동 베지어',
    });
    expect({
      for (final k in KeyPathKind.values) k: k.labelFor(AppLanguage.ja),
    }, {
      KeyPathKind.linear: 'リニア',
      KeyPathKind.bezier: 'ベジェ',
      KeyPathKind.continuousBezier: '連続ベジェ',
      KeyPathKind.autoBezier: '自動ベジェ',
    });
  });

  test("English is each model's own label", () {
    const en = AppLanguage.en;
    for (final m in LayerBlendMode.values) {
      expect(m.labelFor(en), m.label);
    }
    for (final m in BrushBlendMode.values) {
      expect(m.labelFor(en), m.label);
    }
    for (final m in separable) {
      expect(m.labelFor(en), m.label);
    }
    for (final k in EffectKind.values) {
      expect(k.labelFor(en), k.label);
    }
    for (final m in selection) {
      expect(m.labelFor(en), m.label);
    }
    for (final k in KeySideKind.values) {
      expect(k.labelFor(en), k.label);
    }
    for (final k in KeyPathKind.values) {
      expect(k.labelFor(en), k.label);
    }
    for (final preset in AppFxPreset.values) {
      expect(preset.labelFor(en), preset.label);
    }
  });
}
