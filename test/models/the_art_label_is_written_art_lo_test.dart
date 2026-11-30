// 🗣️H103 (유저 2026-11-30): 「미술 색라벨 부활 … 대신 색라벨 첫번째 미술
// 아가리가 아니라 미술LO가 되도록. 실제 보이는 글자도 미술LO라고 써지도록」
// · Q1 「LO공정에 있는 모든것. 소재만 LO로 바뀌는것임」 · Q2 「미술LO 로 시작」
// · Q7 「라벨은 그대로 둔다」 — 美術 is a stage of the colour labels again:
// its 소재 is written 미술LO, it offers what LO offers, an image row is born
// wearing it, and a file says it in a word of its own.
// ↩️F-578 (유저 2026-11-10) had taken 美術 out of the labels.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerMarkChipText, layerMarkFlyoutEntries;
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

void main() {
  const art = LayerMark(process: LayerProcess.art);
  const artAd = LayerMark(
    process: LayerProcess.art,
    revise: LayerRevise.animationDirector,
  );

  void speak(AppLanguage language) {
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    AppText.settings.value = AppLanguageSettings(programLanguage: language);
  }

  test('美術 stands among the stages, after the conte and before LO', () {
    expect(LayerProcess.values, [
      LayerProcess.paper,
      LayerProcess.conte,
      LayerProcess.art,
      LayerProcess.layout,
      LayerProcess.roughKey,
      LayerProcess.key,
      LayerProcess.inbetween,
      LayerProcess.finish,
    ]);
  });

  test('it offers 미술LO and then every correction LO offers — by LO\'s own '
      'list, not a copy of it', () {
    expect(revisesFor(LayerProcess.art), revisesFor(LayerProcess.layout));
    expect(labelsOf(LayerProcess.art), [
      art,
      for (final revise in revisesFor(LayerProcess.layout))
        LayerMark(process: LayerProcess.art, revise: revise),
    ]);
    expect(everyLayerMark(), containsAll(labelsOf(LayerProcess.art)));
    expect(
      {for (final label in everyLayerMark()) label.keySlug},
      hasLength(everyLayerMark().length),
      reason: 'every label is addressed by a slug of its own',
    );
  });

  test('its 소재 is WRITTEN LO and holds no step — a correction is written '
      'as itself', () {
    expect(art.step, isNull);
    expect(art.revise, isNull);
    expect(art.shownStep, LayerProcess.layout);
    expect(art.keySlug, 'art');
    expect(art.stepText, LayerProcess.layout.abbreviation);
    expect(artAd.shownStep, LayerRevise.animationDirector);
    expect(artAd.keySlug, 'art-animation-director');
    for (final process in LayerProcess.values) {
      if (process != LayerProcess.art && process != LayerProcess.paper) {
        expect(
          LayerMark(process: process).shownStep,
          isNull,
          reason: '$process: every other 소재 is written 소재',
        );
      }
    }
  });

  test('the chip and the name read 미술LO in the program language', () {
    speak(AppLanguage.ko);
    expect(layerMarkChipText(art), (process: '미술', step: 'LO'));
    expect(layerMarkChipText(artAd), (process: '미술', step: '작감'));
    expect(art.labelFor(AppLanguage.ko), '미술 레이아웃');

    speak(AppLanguage.ja);
    expect(layerMarkChipText(art), (process: '美術', step: 'LO'));
    expect(art.labelFor(AppLanguage.ja), '美術 レイアウト');

    speak(AppLanguage.en);
    expect(layerMarkChipText(art), (process: 'ART', step: 'LO'));
    expect(art.displayName, 'Art Layout');
  });

  test('the popover lists 美術\'s 소재 as LO — every other stage\'s first '
      'row reads 上がり, and 用紙\'s the stage it is the paper of', () {
    speak(AppLanguage.ko);
    final strings = AppText.strings;
    final firstRows = {
      for (final entry in layerMarkFlyoutEntries(onSelected: (_) {}))
        if (entry case PanelFlyoutItem(
          :final keyValue,
          :final submenuBuilder?,
        ))
          keyValue: (submenuBuilder().first as PanelFlyoutItem).label,
    };
    expect(firstRows, {
      for (final process in LayerProcess.values)
        'layer-mark-stage-${process.jsonValue}': switch (process) {
          LayerProcess.art || LayerProcess.paper => '레이아웃',
          _ => strings.tlLayerMarkSource,
        },
    });
  });

  test('用紙 is the paper of 美術 too, written 用紙 over 美術', () {
    const paperOfArt = LayerMark.paper(LayerProcess.art);
    expect(labelsOf(LayerProcess.paper), contains(paperOfArt));
    expect(paperOfArt.shownStep, LayerProcess.art);
    speak(AppLanguage.ko);
    expect(layerMarkChipText(paperOfArt), (process: '용지', step: '미술'));
  });

  test('an image row is born 미술LO, an animation row LO', () {
    expect(LayerMark.bornOfKind(LayerKind.image), art);
    expect(
      LayerMark.bornOfKind(LayerKind.animation),
      const LayerMark(process: LayerProcess.layout),
    );
  });

  test('美術 keeps no staff, as 用紙 keeps none', () {
    expect(staffHolderOf(LayerProcess.art), isNull);
  });

  test('a file says 美術 in a word of its own, and every label comes back '
      'as it was written', () {
    expect(art.toJson(), {'process': 'art'});
    expect(artAd.toJson(), {'process': 'art', 'revise': 'animation-director'});
    expect(const LayerMark.paper(LayerProcess.art).toJson(), {
      'process': 'paper',
      'paperOf': 'art',
    });
    for (final label in everyLayerMark()) {
      expect(LayerMark.fromJson(label.toJson()), label, reason: label.keySlug);
      expect(
        LayerMark.fromJson(label.withTake(3).toJson()),
        label.withTake(3),
        reason: '${label.keySlug} at take 3',
      );
    }
  });

  test('🗣️Q7: a label of LO stays LO — a file carried from 美術 to LO is '
      'not read back as 美術', () {
    expect(
      LayerMark.fromJson({'process': 'layout'}),
      const LayerMark(process: LayerProcess.layout),
    );
  });
}
