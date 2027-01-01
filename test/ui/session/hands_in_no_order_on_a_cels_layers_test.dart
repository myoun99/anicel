import 'dart:math' as math;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/pill_row_clipboard.dart' show linkDuplicateActiveRow;

/// 🗣️유저 2026-12-31: 「이너레이어는 … 절대 버그 안나도록 최대한 다방면으로
/// 검증하고 철저하게하자」 — hands on what a cel holds in no order at all, and
/// after each what every cel holds and what is still selected, against a
/// telling of it that shares no line with the app.
///
/// 🚨What is selected is what was, for as long as it is there, whatever is
/// done around it. ↩️A folder dissolved handed its selection to the one
/// around it, and the next delete took what nobody had picked (F-759, 상담
/// 2027-01-01).
void main() {
  for (var seed = 1; seed <= 40; seed += 1) {
    test('hands in no order leave every cel and the selection as told '
        '(#$seed)', () {
      final hand = _Hand(seed);
      for (var step = 0; step < 120; step += 1) {
        hand.doesSomething();
      }
    });
  }
}

/// A thing in a cel, one and the same however often its cel is written.
class _Thing {
  _Thing.layer() : held = null;
  _Thing.folder(List<_Thing> this.held);
  _Thing._(this.id, this.held);

  static int _made = 0;
  int id = _made += 1;
  final List<_Thing>? held;
  bool eye = true;
  bool shut = false;

  _Thing copy() => _Thing._(id, held?.map((it) => it.copy()).toList())
    ..eye = eye
    ..shut = shut;

  /// The same made of others.
  _Thing twice() =>
      (held == null
            ? _Thing.layer()
            : _Thing.folder([for (final it in held!) it.twice()]))
        ..eye = eye
        ..shut = shut;

  int get layers => held == null
      ? 1
      : held!.fold(0, (count, it) => count + it.layers);
}

typedef _Cel = List<_Thing>;

/// Whose a cel is: its id, and the row its pictures are kept under.
typedef _Id = ({LayerId home, FrameId cel});
/// What each cel holds, and the rows it is on: two linked with each other
/// share a cel, and each shows it on blocks of its own. One whose link was
/// cut has cels of the same ids, and they are others.
class _Film {
  _Film(this.cels, this.rowsOf);

  final Map<_Id, _Cel> cels;
  final Map<_Id, Set<LayerId>> rowsOf;

  _Cel operator [](_Id cel) => cels[cel]!;
  void operator []=(_Id cel, _Cel holds) => cels[cel] = holds;

  _Film copy() => _Film(
    {
      for (final MapEntry(:key, :value) in cels.entries)
        key: [for (final it in value) it.copy()],
    },
    {for (final MapEntry(:key, :value) in rowsOf.entries) key: {...value}},
  );

  /// A cel goes from every row it is on.
  void take(_Id cel) {
    rowsOf.remove(cel);
    cels.remove(cel);
  }
}

typedef _Line = ({LayerId row, FrameId cel, _Thing? thing, List<int> at});

class _Hand {
  _Hand(this.seed) : _dice = math.Random(seed) {
    addTearDown(session.dispose);
    final a = drawingRow(session, const [3, 6]);
    final b = drawingRow(session, const [3]);
    session.selectLayer(a);
    final known = {for (final it in session.requireActiveCut.layers) it.id};
    LayerId linked() {
      session.selectLayer(a);
      linkDuplicateActiveRow(session);
      final made = session.requireActiveCut.layers
          .singleWhere((it) => !known.contains(it.id))
          .id;
      known.add(made);
      return made;
    }

    final parted = linked();
    session.layerVerbs.unlinkLayers([parted]);
    final twin = linked();
    rows = [a, twin, b, parted];
    _homes = {a: a, twin: a, b: b, parted: parted};
    for (final row in rows) {
      for (final frame in session.layerById(row)!.frames) {
        final id = (home: _homes[row]!, cel: frame.id);
        film[id] = [_Thing.layer()];
        (film.rowsOf[id] ??= {}).add(row);
        _numbers[film[id].single.id] = 1;
      }
    }
    final own = session.layerById(a)!.frames.length;
    expect(
      (film.cels.length, {for (final id in film.cels.keys) id.cel}.length),
      (own * 2 + session.layerById(b)!.frames.length, film.cels.length - own),
      reason: 'premise: the twin shares its cels, and the one whose link was '
          'cut has others of the same ids',
    );
  }

  final int seed;
  final math.Random _dice;
  final session = EditorSessionManager(
    initialProject: createDefaultProject(),
  );
  late final List<LayerId> rows;
  late final Map<LayerId, LayerId> _homes;

  _Film film = _Film({}, {});
  final _past = <_Film>[];
  final _next = <_Film>[];

  /// The number each layer goes by in the app: once given, for good.
  final _numbers = <int, int>{};

  /// What is selected: a cel, or a thing in one, on a row.
  Set<({LayerId row, FrameId cel, int? thing})> selected = {};
  final said = <String>[];
  late final List<_Id> _cels = film.cels.keys.toList();

  _Id _celOf(({LayerId row, FrameId cel}) of) =>
      (home: _homes[of.row]!, cel: of.cel);
  _Id _idOf(_Line line) => _celOf((row: line.row, cel: line.cel));

  Iterable<_Line> _linesIn(LayerId row, _Id id) sync* {
    final cel = id.cel;
    yield (row: row, cel: cel, thing: null, at: const []);
    Iterable<_Line> under(_Cel of, List<int> at) sync* {
      for (final (index, thing) in of.indexed) {
        yield (row: row, cel: cel, thing: thing, at: [...at, index]);
        yield* under(thing.held ?? const [], [...at, index]);
      }
    }

    yield* under(film[id], const []);
  }

  List<_Line> get _lines => [
    for (final MapEntry(key: cel, value: rows) in film.rowsOf.entries)
      for (final row in rows) ..._linesIn(row, cel),
  ];

  CelNodeHeld _heldOf(_Line line) =>
      (row: line.row, cel: line.cel, at: line.at);

  T _one<T>(List<T> of) => of[_dice.nextInt(of.length)];

  static _Cel _copy(_Cel of) => [for (final it in of) it.copy()];

  static bool _isUnder(List<int> at, List<int> over) =>
      at.length > over.length &&
      [for (var i = 0; i < over.length; i += 1) i].every(
        (i) => at[i] == over[i],
      );

  /// [film]'s cel's list the place [at] is in.
  static _Cel _listOf(_Cel cel, List<int> at) => at
      .take(at.length - 1)
      .fold(cel, (list, index) => list[index].held!);

  void doesSomething() {
    final lines = _lines;
    final inside = [
      for (final line in lines)
        if (line.thing != null) line,
    ];
    final folders = [
      for (final line in inside)
        if (line.thing!.held != null) line,
    ];
    final hands = <(String, void Function())>[
      if (lines.isNotEmpty) ...[
        for (var i = 0; i < 3; i += 1) ('select', () => _selects(lines)),
        ('delete', () => _deletes(_one(inside))),
        ('delete', () => _deletes(_one(inside))),
        if (_dice.nextInt(4) == 0) ('delete', () => _deletes(_one(lines))),
        ('add', () => _adds(_one(inside))),
        ('add', () => _adds(_one(inside))),
        ('twice', () => _twice(_one(inside))),
        ('folder', () => _folders(_one(inside))),
        ('folder', () => _folders(_one(inside))),
        ('eye', () => _blinks(_one(inside))),
        ('move', () => _moves(_one(inside))),
        ('carry', () => _carries(_one(inside), _one(lines))),
        ('carry', () => _carries(_one(inside), _one(lines))),
      ],
      if (folders.isNotEmpty) ...[
        ('dissolve', () => _dissolves(_one(folders))),
        ('dissolve', () => _dissolves(_one(folders))),
        ('turn', () => _turns(_one(folders))),
      ],
      if (_past.isNotEmpty)
        for (var i = 0; i < 4; i += 1) ('undo', _undoes),
      if (_next.isNotEmpty)
        for (var i = 0; i < 4; i += 1) ('redo', _redoes),
    ];
    final (name, does) = _one(hands);
    said.add(name);
    does();
    _holds();
  }

  /// [app] done by the app and [told] to the film, as one step — or none
  /// where nothing is any other for it.
  void _step(void Function() app, void Function(_Film) told) {
    final before = session.historyManager.undoCount;
    app();
    final next = film.copy();
    told(next);
    final steps = session.historyManager.undoCount - before;
    if (steps == 0) {
      expect(_said(next), _said(film), reason: 'no step taken: $_story');
      return;
    }
    expect(steps, 1, reason: 'one step: $_story');
    _past.add(film);
    _next.clear();
    film = next;
  }

  String get _story => '#$seed ${said.join(' · ')}';

  void _selects(List<_Line> lines) {
    final many = 1 + _dice.nextInt(4);
    final picked = {
      for (var i = 0; i < many; i += 1)
        if (_one(lines) case final line)
          (row: line.row, cel: line.cel, thing: line.thing?.id): line,
    };
    selected = picked.keys.toSet();
    session.rowSelectionVerbs.rowSelection.value = [
      for (final line in picked.values) CelNodeRowAddress(_heldOf(line)),
    ];
    said.last = 'select ${picked.values.map(_name).join(' ')}';
  }

  String _name(_Line line) =>
      '${rows.indexOf(line.row)}/${_cels.indexOf(_idOf(line))}'
      '${line.at}';

  bool _isSelected(_Line line) =>
      selected.contains((row: line.row, cel: line.cel, thing: line.thing?.id));

  /// Every line a press on [line] reaches.
  List<_Line> _reached(_Line line) => _isSelected(line)
      ? [
          for (final it in _lines)
            if (_isSelected(it)) it,
        ]
      : [line];

  List<CelNodeHeld> _pressed(_Line line) {
    said.last += ' ${_name(line)}';
    return session.rowSelectionVerbs.celNodesActedOnBy(_heldOf(line));
  }

  void _deletes(_Line line) {
    final reached = _reached(line);
    final held = _pressed(line);
    _step(() => session.deleteCelNodes(held), (film) {
      final going = {
        for (final it in reached)
          if (it.thing == null) _idOf(it),
      };
      for (final cel in film.cels.keys) {
        final taken = [
          for (final it in reached)
            if (_idOf(it) == cel && it.thing != null && !going.contains(cel))
              it.thing!.id,
        ];
        final left = _copy(film[cel]);
        void out(_Cel from) {
          from.removeWhere((it) => taken.contains(it.id));
          for (final it in from) {
            out(it.held ?? []);
          }
        }

        out(left);
        if (left.any((it) => it.layers > 0)) {
          film[cel] = left;
        }
      }
      going.forEach(film.take);
    });
  }

  void _adds(_Line line) {
    _pressed(line);
    final known = _numbersIn(line);
    _step(() => session.celLayers.add(line.row, line.cel), (film) {
      // Over the one stood on, which is the app's own affair: found where it
      // came.
      final made = _Thing.layer();
      final layers = session.layerById(line.row)!.frameById(line.cel)!.layers;
      final number = layers.layers
          .singleWhere((it) => !known.contains(it.number))
          .number;
      _numbers[made.id] = number;
      final at = layers.placeOf(number)!;
      _listOf(film[_idOf(line)], at).insert(at.last, made);
    });
  }

  Set<int> _numbersIn(_Line line) => {
    for (final it
        in session.layerById(line.row)!.frameById(line.cel)!.layers.layers)
      it.number,
  };

  void _twice(_Line line) {
    _pressed(line);
    final known = _numbersIn(line);
    _step(
      () => session.celLayers.duplicate([_heldOf(line)], nameOf: (_) => null),
      (film) {
        final list = _listOf(film[_idOf(line)], line.at);
        final copy = list[line.at.last].twice();
        list.insert(line.at.last + 1, copy);
        _numberFrom(line.row, line.cel, film, known);
      },
    );
  }

  /// The numbers the app gave what is told of [cel] without one: none of
  /// those it [known].
  void _numberFrom(
    LayerId row,
    FrameId cel,
    _Film film,
    Set<int> known,
  ) {
    void number(_Cel told, List<CelLayerNode> nodes) {
      expect(nodes, hasLength(told.length), reason: _story);
      for (final (index, thing) in told.indexed) {
        switch (nodes[index]) {
          case CelLayer(number: final it):
            if (thing.held == null && _numbers[thing.id] == null) {
              expect(known, isNot(contains(it)), reason: _story);
              _numbers[thing.id] = it;
            }
          case CelFolder(:final nodes):
            number(thing.held ?? const [], nodes);
        }
      }
    }

    number(
      film[_celOf((row: row, cel: cel))],
      session.layerById(row)!.frameById(cel)!.layers.nodes,
    );
  }

  void _folders(_Line line) {
    _pressed(line);
    _step(
      () => session.celLayers.folder([_heldOf(line)], laying: laidPlain),
      (film) {
        final list = _listOf(film[_idOf(line)], line.at);
        list[line.at.last] = _Thing.folder([list[line.at.last]]);
      },
    );
  }

  void _dissolves(_Line line) {
    _pressed(line);
    _step(() => session.celLayers.unfolder(_heldOf(line)), (film) {
      final list = _listOf(film[_idOf(line)], line.at);
      final folder = list.removeAt(line.at.last);
      list.insertAll(line.at.last, folder.held!);
    });
  }

  void _turns(_Line line) {
    _pressed(line);
    final shut = !line.thing!.shut;
    _step(
      () => session.celLayers.turn(_heldOf(line), collapsed: shut),
      (film) => _listOf(film[_idOf(line)], line.at)[line.at.last].shut = shut,
    );
  }

  void _blinks(_Line line) {
    final reached = [
      for (final it in _reached(line))
        if (it.thing != null) it,
    ];
    final held = [
      for (final it in _pressed(line))
        if (it.at.isNotEmpty) it,
    ];
    final open = !line.thing!.eye;
    _step(
      () => session.celLayers.lay(
        held,
        (now) => now.withEye(isVisible: open),
      ),
      (film) {
        for (final it in reached) {
          _listOf(film[_idOf(it)], it.at)[it.at.last].eye = open;
        }
      },
    );
  }

  /// Those of [reached] in one cel that no other of them holds, the lowest
  /// first.
  static List<_Line> _outermost(List<_Line> reached) => [
    for (final it in reached)
      if (it.thing != null && !reached.any((over) => _isUnder(it.at, over.at)))
        it,
  ];

  /// A gap of [cel]: how it is told, and told where [things] go.
  (List<int>, void Function(List<_Thing> things)) _gapIn(_Cel cel) {
    final lists = <(List<int>, _Cel)>[];
    void find(List<int> at, _Cel list) {
      lists.add((at, list));
      for (final (index, thing) in list.indexed) {
        if (thing.held case final held?) find([...at, index], held);
      }
    }

    find(const [], cel);
    final (at, list) = _one(lists);
    final index = _dice.nextInt(list.length + 1);
    return ([...at, index], (things) => list.insertAll(index, things));
  }

  void _moves(_Line line) {
    final held = _pressed(line);
    final reached = _reached(line);
    // As the panel carries it: with those selected of its own cel and row.
    final here = _outermost([
      for (final it in reached)
        if (it.cel == line.cel && it.row == line.row) it,
    ]);
    if (here.length != 1 && _isSelected((
      row: line.row,
      cel: line.cel,
      thing: null,
      at: const [],
    ))) {
      return;
    }
    final next = film.copy();
    final things = [
      for (final it in here) _listOf(next[_idOf(line)], it.at)[it.at.last],
    ];
    for (final it in here.reversed) {
      _listOf(next[_idOf(line)], it.at).removeAt(it.at.last);
    }
    final (gap, put) = _gapIn(next[_idOf(line)]);
    put(things);
    said.last += ' -> $gap';
    _step(
      () => session.celLayers.move([
        for (final it in held)
          if (it.cel == line.cel && it.row == line.row) it,
      ], gap),
      (film) => film[_idOf(line)] = next[_idOf(line)],
    );
  }

  /// What is held of [line]'s cel let go in the cel [into] is on, where that
  /// is another (F-766).
  void _carries(_Line line, _Line into) {
    if (_idOf(into) == _idOf(line)) {
      return;
    }
    final here = _outermost([
      for (final it in _reached(line))
        if (it.cel == line.cel && it.row == line.row) it,
    ]);
    final next = film.copy();
    final (gap, put) = _gapIn(next[_idOf(into)]);
    put([for (final it in here) it.thing!.twice()]);
    final left = next[_idOf(line)];
    for (final it in here.reversed) {
      _listOf(left, it.at).removeAt(it.at.last);
    }
    if (left.every((it) => it.layers == 0)) {
      left.add(_Thing.layer());
    }
    said.last += ' ${_name(line)} -> ${_name(into)}$gap';
    final (from, to) = (_numbersIn(line), _numbersIn(into));
    _step(
      () => session.celLayers.carry([
        for (final it in here) _heldOf(it),
      ], (row: into.row, cel: into.cel, at: gap), nameOf: (node) => node.name),
      (film) {
        film[_idOf(line)] = left;
        film[_idOf(into)] = next[_idOf(into)];
        _numberFrom(line.row, line.cel, film, from);
        _numberFrom(into.row, into.cel, film, to);
      },
    );
  }

  void _undoes() => _walks(session.undo, _past, _next, -1);
  void _redoes() => _walks(session.redo, _next, _past, 1);

  void _walks(
    void Function() step,
    List<_Film> from,
    List<_Film> to,
    int by,
  ) {
    final before = session.historyManager.undoCount;
    // The first press may only walk to where it was done.
    for (
      var press = 0;
      press < 3 && session.historyManager.undoCount == before;
      press += 1
    ) {
      step();
    }
    expect(session.historyManager.undoCount, before + by, reason: _story);
    to.add(film);
    film = from.removeLast();
  }

  /// The film as the app's own words for it.
  Map<_Id, String> _said(_Film film) => {
    for (final MapEntry(:key, :value) in film.cels.entries)
      key: _saidOf(value),
  };

  String _saidOf(_Cel cel) => [
    for (final it in cel)
      '${it.held == null ? _numbers[it.id] : '(${_saidOf(it.held!)})'}'
          '${it.eye ? '' : '-'}${it.shut ? '_' : ''}',
  ].join(' ');

  String _shownOf(List<CelLayerNode> nodes) => [
    for (final node in nodes)
      '${switch (node) {
        CelLayer(:final number) => '$number',
        CelFolder(:final nodes) => '(${_shownOf(nodes)})',
      }}${node.laying.isVisible ? '' : '-'}'
          '${node is CelFolder && node.collapsed ? '_' : ''}',
  ].join(' ');

  void _holds() {
    final told = _said(film);
    for (final row in rows) {
      final layer = session.layerById(row)!;
      final shown = {
        for (final block in layer.timeline.values)
          ?block.frameId: _shownOf(
            layer.frameById(block.frameId!)?.layers.nodes ?? const [],
          ),
      };
      expect(shown, {
        for (final MapEntry(:key, :value) in told.entries)
          if (film.rowsOf[key]!.contains(row)) key.cel: value,
      }, reason: _story);
    }

    final byPlace = {
      for (final it in _lines) CelNodeRowAddress(_heldOf(it)): it,
    };
    final still = <({LayerId row, FrameId cel, int? thing})>{};
    for (final it in session.rowSelectionVerbs.selectedCelNodes) {
      final line = byPlace[CelNodeRowAddress(it)];
      expect(line, isNotNull, reason: 'held where nothing is: $_story');
      final key = (row: line!.row, cel: line.cel, thing: line.thing?.id);
      expect(
        selected,
        contains(key),
        reason: 'in the hand, picked by nobody: ${_name(line)} $_story',
      );
      expect(still.add(key), isTrue, reason: 'held twice: $_story');
    }
    for (final line in _lines) {
      if (_isSelected(line)) {
        expect(
          still,
          contains((row: line.row, cel: line.cel, thing: line.thing?.id)),
          reason: 'let go of, and still there: ${_name(line)} $_story',
        );
      }
    }
    selected = still;
  }
}
