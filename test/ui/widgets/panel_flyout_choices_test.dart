import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../../tool/source_brackets.dart';
import '../../helpers/dart_sources.dart';

/// 🚨THE VALUE PICKER MARKS THE CURRENT VALUE BY COLOUR.
///
/// Six flyouts used to spell this loop out, and all six marked the current
/// value `checked` — the trailing check glyph 「선택 표시는 색상만」 forbids.
/// [PanelFlyoutValueChoices.asFlyoutValueChoices] is the one place now (the
/// enum spelling rides on it), so the mark is pinned here;
/// `panel_flyout_test.dart` pins what `selected` paints (accent, no glyph).
void main() {
  test('one item per value, keyed by name, the current one selected and '
      'none of them a toggle', () {
    OnionSkinMode? picked;
    final items = OnionSkinMode.values.asFlyoutChoices(
      current: OnionSkinMode.values.last,
      keyPrefix: 'probe-',
      labelOf: (mode) => 'label ${mode.name}',
      onPicked: (mode) => picked = mode,
    ).cast<PanelFlyoutItem>();

    expect(
      [for (final item in items) item.keyValue],
      [for (final mode in OnionSkinMode.values) 'probe-${mode.name}'],
    );
    expect(
      [for (final item in items) item.label],
      [for (final mode in OnionSkinMode.values) 'label ${mode.name}'],
    );
    expect(
      [for (final item in items) item.selected],
      [
        for (final mode in OnionSkinMode.values)
          mode == OnionSkinMode.values.last,
      ],
      reason: 'the current value is the SELECTED row — colour, not a glyph',
    );
    expect(
      [for (final item in items) item.checked],
      everyElement(isNull),
      reason: '`checked` is a toggle\'s field; a value picker has none',
    );

    items.first.onSelected!();
    expect(picked, OnionSkinMode.values.first);
  });

  // F-230: a device's name, a cut, an instruction — values that are not an
  // enum's are picked from the same list.
  test('any value picks the same way: its own key, an icon when it has one, '
      'a null among them is a value like the rest', () {
    String? picked = 'unpicked';
    List<PanelFlyoutItem> choices(String? current) =>
        <String?>[null, 'a', 'b']
            .asFlyoutValueChoices(
              current: current,
              choiceOf: (value) => PanelFlyoutChoice(
                key: 'probe-${value ?? 'none'}',
                label: value ?? 'None',
                icon: value == 'b' ? Icons.star : null,
              ),
              onPicked: (value) => picked = value,
            )
            .cast<PanelFlyoutItem>();

    final items = choices(null);
    expect([for (final item in items) item.keyValue], [
      'probe-none',
      'probe-a',
      'probe-b',
    ]);
    expect([for (final item in items) item.label], ['None', 'a', 'b']);
    expect([for (final item in items) item.icon], [null, null, Icons.star]);
    expect(
      [for (final item in items) item.selected],
      [true, false, false],
      reason: 'null is the current value here, and it is in the list',
    );
    expect(
      [for (final item in choices('gone')) item.selected],
      everyElement(isFalse),
      reason: 'a current value the list does not hold marks no row',
    );

    items.first.onSelected!();
    expect(picked, isNull);
    items.last.onSelected!();
    expect(picked, 'b');
  });

  // 🗣️F-691 (유저 2026-12-10): 「버튼 하나로 하고 누를때마다 바뀌게하고 이름
  // 바뀌게하면 되잖아」 — the palettes' compact and cards, the pool's list
  // and icons.
  test('a way of looking that is one of two is ONE row: it reads the other '
      'way, a press turns to it, and its key is the same either way', () {
    final turned = <String>[];
    PanelFlyoutItem row(String now) => ('list', 'icons').asFlyoutSwitch(
      keyValue: 'probe-view',
      now: now,
      faceOf: (way) => (
        label: 'label $way',
        icon: way == 'icons' ? Icons.grid_view : Icons.view_list,
      ),
      onSwitched: turned.add,
    );

    for (final (now, other, icon) in [
      ('list', 'icons', Icons.grid_view),
      ('icons', 'list', Icons.view_list),
    ]) {
      final item = row(now);
      expect(item.keyValue, 'probe-view', reason: now);
      expect(item.label, 'label $other', reason: 'where a press goes');
      expect(item.icon, icon, reason: now);
      expect(item.checked, isNull, reason: 'it names a way, ticks none');
      expect(item.selected, isFalse, reason: now);
      item.onSelected!();
    }
    expect(turned, ['icons', 'list']);
  });

  // F-691: three ⋮ lists spelled the loop out again after it was one — the
  // palettes' view, the pool's, the colour panel's — each ticking the way
  // in force.
  test("⛔no menu row ticks a value in force: `checked:` is a toggle's, "
      'never a comparison', () {
    final checks = <String>[];
    for (final file in dartFilesUnder('lib/src/ui')) {
      final code = codeOnly(file.readAsStringSync());
      const call = 'PanelFlyoutItem(';
      var at = code.indexOf(call);
      while (at >= 0) {
        final checked = namedArgument(code, at + call.length - 1, 'checked');
        if (checked != null) checks.add('${libPath(file)} | $checked');
        at = code.indexOf(call, at + 1);
      }
    }

    expect(
      checks,
      contains('lib/src/ui/media/media_pool_panel.dart | now.presets'),
      reason: "⛔premise: the scan reads the rows' ticks",
    );
    expect(
      checks.where((check) => check.contains('==')),
      isEmpty,
      reason: 'the one in force is `selected` — asFlyoutChoices, or one row '
          'of two (asFlyoutSwitch)',
    );
  });
}
