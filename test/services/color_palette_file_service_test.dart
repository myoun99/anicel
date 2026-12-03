import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import '../helpers/palette_places.dart';
import '../helpers/project_scratch_folder.dart';

/// I-131 (Procreate's palettes): named palettes of thirty places, one of
/// them the default, and the recent colours — the model the palette panel
/// and the places under the pickers both change.
void main() {
  const red = 0xFFE53935;
  const blue = 0xFF1E88E5;
  const white = 0xFFFFFFFF;

  ColorPaletteState two() => ColorPaletteState(
    palettes: [
      NamedPalette(
        id: 'p1',
        name: 'Skin',
        slots: NamedPalette.placed(placesOf(const [red, blue, null, red])),
      ),
      NamedPalette(
        id: 'p4',
        name: 'Sky',
        slots: NamedPalette.placed(placesOf(const [blue])),
      ),
    ],
    defaultId: 'p1',
  );

  List<int?> slotsOf(ColorPaletteState state, String id) => [
    for (final place
        in state.palettes.firstWhere((palette) => palette.id == id).slots)
      place?.color,
  ];

  test('recent colors dedupe to the front and cap at the limit', () {
    var state = ColorPaletteState.starter('Palette 1');
    for (var i = 0; i < 14; i += 1) {
      state = state.withRecentColor(0xFF000000 + i);
    }
    expect(state.recent, hasLength(ColorPaletteState.maxRecent));
    expect(state.recent.first, 0xFF000000 + 13);

    // Re-using an old color promotes it without duplicating.
    state = state.withRecentColor(0xFF000000 + 10);
    expect(state.recent.first, 0xFF000000 + 10);
    expect(state.recent.where((c) => c == 0xFF000000 + 10), hasLength(1));

    // The current front is a no-op (wheel drags won't churn the row).
    final same = state.withRecentColor(state.recent.first);
    expect(identical(same, state), isTrue);
  });

  test('a machine with no palette starts on one, the default, holding the '
      'quick swatches the single row started with', () {
    final starter = ColorPaletteState.starter('Palette 1');
    expect(starter.palettes, hasLength(1));
    expect(starter.defaultPalette.name, 'Palette 1');
    expect(starter.defaultPalette.slots, hasLength(NamedPalette.slotCount));
    expect(
      starter.defaultPalette.slots.take(4),
      placesOf(ColorPaletteState.starterColors),
    );
    expect(starter.defaultPalette.slots.skip(4), everyElement(isNull));
    expect(starter.recent, isEmpty);
  });

  test('an empty place takes the current colour — one the palette already '
      'holds goes in all the same', () {
    final filled = two().filled('p1', 2, red);
    expect(slotsOf(filled, 'p1').take(4), [red, blue, red, red]);
    expect(slotsOf(filled, 'p4'), slotsOf(two(), 'p4'), reason: 'p4 alone');
  });

  test('two places trade — a move, where the other was empty', () {
    final traded = two().traded('p1', 0, 1);
    expect(slotsOf(traded, 'p1').take(4), [blue, red, null, red]);

    final moved = two().traded('p1', 3, 2);
    expect(slotsOf(moved, 'p1').take(4), [red, blue, red, null]);
  });

  test('taking a colour out empties every place holding it, and the places '
      'stay where they are', () {
    final emptied = two().emptied('p1', red);
    expect(slotsOf(emptied, 'p1').take(4), [null, blue, null, null]);
    expect(slotsOf(emptied, 'p1'), hasLength(NamedPalette.slotCount));
    expect(two().palettes.first.holds(red), isTrue);
    expect(emptied.palettes.first.holds(red), isFalse);
  });

  test('a double-click delete empties that one place — the same colour '
      'elsewhere stays', () {
    final cleared = two().cleared('p1', 0);
    expect(slotsOf(cleared, 'p1').take(4), [null, blue, null, red]);
    expect(slotsOf(cleared, 'p4'), slotsOf(two(), 'p4'), reason: 'p4 alone');
  });

  test('a palette moves before another, and last before none — the brush '
      'groups\' own move (I-131)', () {
    List<String> idsOf(ColorPaletteState state) => [
      for (final palette in state.palettes) palette.id,
    ];
    final three = two().withNewPalette('Palette 2');
    expect(idsOf(three), ['p5', 'p1', 'p4']);
    expect(idsOf(three.moved('p4', 'p5')), ['p4', 'p5', 'p1']);
    expect(idsOf(three.moved('p5', null)), ['p1', 'p4', 'p5']);
    expect(three.moved('gone', 'p5'), same(three));
  });

  test('folding and locking are each palette\'s own, and a lock keeps the '
      'places where they stand', () {
    final locked = two().withLocked('p1', locked: true);
    expect(locked.palettes.first.locked, isTrue);
    expect(locked.palettes[1].locked, isFalse);
    expect(slotsOf(locked, 'p1'), slotsOf(two(), 'p1'));

    final folded = two().withFolded('p4', folded: true);
    expect([for (final palette in folded.palettes) palette.folded], [
      false,
      true,
    ]);
    expect(
      folded.withFolded('p4', folded: false).palettes[1].folded,
      isFalse,
    );
  });

  test('a rename trims the name, and a blank one keeps the name it had', () {
    expect(two().renamed('p4', '  Sea ').palettes[1].name, 'Sea');
    expect(two().renamed('p4', '   ').palettes[1].name, 'Sky');
  });

  test('a new palette is empty, on top, and the default — as Procreate '
      'makes one', () {
    final made = two().withNewPalette('Palette 2');
    expect(made.palettes.map((palette) => palette.name), [
      'Palette 2',
      'Skin',
      'Sky',
    ]);
    expect(made.palettes.first.slots, everyElement(isNull));
    expect(made.palettes.first.slots, hasLength(NamedPalette.slotCount));
    expect(made.defaultId, made.palettes.first.id);
    expect(
      made.palettes.first.id,
      'p5',
      reason: 'one past the highest number among the ids',
    );
  });

  test('a copy stands right after its palette, under a new id and the name '
      'it is given', () {
    final copied = two().duplicated('p1', 'Skin copy');
    expect(copied.palettes.map((palette) => palette.name), [
      'Skin',
      'Skin copy',
      'Sky',
    ]);
    expect(copied.palettes[1].slots, two().palettes.first.slots);
    expect(copied.palettes[1].id, isNot(anyOf('p1', 'p4')));
    expect(copied.defaultId, 'p1', reason: 'the default stays');
  });

  test('deleting the default makes the top palette left the default; the '
      'last palette is never deleted', () {
    final withoutDefault = two().deleted('p1');
    expect(withoutDefault.palettes.map((palette) => palette.id), ['p4']);
    expect(withoutDefault.defaultId, 'p4');

    final withoutOther = two().deleted('p4');
    expect(withoutOther.defaultId, 'p1');

    final last = withoutDefault.deleted('p4');
    expect(identical(last, withoutDefault), isTrue);
  });

  test('the default and the view are set as asked', () {
    expect(two().withDefault('p4').defaultPalette.name, 'Sky');
    expect(two().withView(PaletteView.cards).view, PaletteView.cards);
  });

  test('a document is read as far as it holds — places laid on thirty, a '
      'default it does not name falls to the first', () {
    final read = ColorPaletteState.fromJson({
      'palettes': [
        {
          'id': 'p2',
          'name': 'Read',
          'slots': [red, 'blue', null, ...List.filled(40, white)],
        },
        {'id': 3, 'name': 'no id'},
      ],
      'default': 'gone',
      'view': 'shelves',
      'recent': [blue, 'red', ...List.filled(20, white)],
    })!;
    expect(read.palettes.map((palette) => palette.id), ['p2']);
    expect(read.defaultId, 'p2');
    expect(read.view, PaletteView.compact);
    expect(read.palettes.first.slots, hasLength(NamedPalette.slotCount));
    expect(
      read.palettes.first.slots.take(4),
      placesOf(const [red, null, null, white]),
    );
    expect(read.recent, hasLength(ColorPaletteState.maxRecent));
    expect(read.recent.first, blue);
  });

  group('F-640 — a place holds its colour and its name as one', () {
    // 유저 2026-12-03: 「팔레트에 등록한 색, 이름 지정할수있게 … 이름은
    // 없는상태 가능」.
    const skin = PaletteColor(red, name: 'skin');
    ColorPaletteState named() => two().withPlace('p1', 0, skin);
    PaletteColor? placeOf(ColorPaletteState state, int index) =>
        state.palettes.first.slots[index];

    test('a trade carries the name with its colour', () {
      final traded = named().traded('p1', 0, 2);
      expect(placeOf(traded, 2), skin);
      expect(placeOf(traded, 0), isNull);
    });

    test('a delete takes the name with its colour, and the place filled '
        'again is unnamed', () {
      final cleared = named().cleared('p1', 0);
      expect(placeOf(cleared, 0), isNull);
      expect(placeOf(cleared.filled('p1', 0, red), 0), const PaletteColor(red));
    });

    test('taking the current colour out takes a named place of it too', () {
      final emptied = named().emptied('p1', red);
      expect(placeOf(emptied, 0), isNull);
      expect(placeOf(emptied, 3), isNull);
    });

    test('a name is trimmed, and a blank one is no name', () {
      expect(skin.named('  cheek ').name, 'cheek');
      expect(skin.named('   ').name, isEmpty);
      expect(skin.withColor(blue), const PaletteColor(blue, name: 'skin'));
    });

    test('a named place is written with its name and read back so; an '
        'unnamed one is its colour alone', () {
      final json = named().palettes.first.toJson();
      expect((json['slots']! as List).take(2), [
        {'color': red, 'name': 'skin'},
        blue,
      ]);
      final read = NamedPalette.fromJson(json)!;
      expect(read.slots.take(4), [
        skin,
        const PaletteColor(blue),
        null,
        const PaletteColor(red),
      ]);
    });
  });

  test('palettes persist through the file service; a corrupt file, and the '
      'single row the file held before I-131, yield the starter', () async {
    final directory = await Directory.systemTemp.createTemp('palette-test');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}/palette.json';

    final service = ColorPaletteFileService(filePath: path);
    final saved = two()
        .withDefault('p4')
        .withView(PaletteView.cards)
        .withFolded('p4', folded: true)
        .withLocked('p1', locked: true)
        .withPlace('p1', 1, const PaletteColor(blue, name: 'sky'))
        .withRecentColor(white);
    await service.save(saved);
    final restored = await ColorPaletteFileService(
      filePath: path,
    ).loadOrDefaults();
    expect(restored.toJson(), saved.toJson());
    expect(restored.view, PaletteView.cards, reason: 'one side writes it');
    expect(
      restored.palettes.first.slots[1],
      const PaletteColor(blue, name: 'sky'),
      reason: 'one side writes the name',
    );
    expect(
      [
        for (final palette in restored.palettes)
          (palette.folded, palette.locked),
      ],
      [(false, true), (true, false)],
    );

    File(path).writeAsStringSync('not json');
    final fallback = await ColorPaletteFileService(
      filePath: path,
    ).loadOrDefaults(starterName: 'パレット 1');
    expect(fallback.palettes.single.name, 'パレット 1');

    File(path).writeAsStringSync(
      '{"version":1,"pinned":[4278190080],"recent":[4294967295]}',
    );
    final before = await ColorPaletteFileService(
      filePath: path,
    ).loadOrDefaults();
    expect(before.toJson(), ColorPaletteState.starter('Palette 1').toJson());
  });
}
