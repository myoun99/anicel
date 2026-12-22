import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/camera_work_marks.dart'
    show CameraKeyRole, cameraArrowArgb, cameraBetweenArgb;
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';

import '../helpers/conte_camera.dart';

/// A cell whose camera moves, as the conte prints it (유저 2026-09-29/30): the
/// canvas the camera sweeps, the trail each corner of its frame draws, the
/// first and last frames in IN's green and OUT's red, and each key's name
/// at its frame's top-left corner.
void main() {
  const metrics = ConteSheetMetrics();
  const green = 0xFF3B6D11;
  const red = 0xFFA32D2D;

  /// An arm of a key's cross as the canvas draws it: two points, 5 apart —
  /// the conte's paper draws none (F-622 — ↩️every key wore one at its
  /// centre, 유저 2026-10-12), and a trail is not one.
  bool crossArm(SheetStroke stroke) =>
      !stroke.closed &&
      stroke.points.length == 2 &&
      ((stroke.points[1] - stroke.points[0]).distance - 5).abs() < 1e-9;

  bool trail(SheetStroke stroke) => !stroke.closed && !crossArm(stroke);

  /// The page of [cells], a cut each, and every mark it prints.
  ({ContePageLayout page, List<SheetMark> marks}) printed(
    List<ConteCellSource> cells,
  ) {
    final source = ConteSheetSource(
      framesPerSecond: 24,
      cuts: [
        for (final (index, cell) in cells.indexed)
          ConteCutSource(
            cameraRoom: ConteCameraRoom.grows,
            cutId: CutId('$index'),
            name: '$index',
            durationFrames: 24,
            cumulativeEndFrames: 24 * (index + 1),
            cells: [cell],
          ),
      ],
    );
    final page = layoutConteSheet(source, metrics: metrics).first;
    return (
      page: page,
      marks: contePageMarks(page, source, words: conteWordsIn(AppLanguage.ja)),
    );
  }

  ConteCellSource still() => const ConteCellSource(
    startFrame: 0,
    endFrameExclusive: 24,
    pictureFrame: 0,
  );

  ConteCellSource moving(ConteCameraWork work) => ConteCellSource(
    startFrame: 0,
    endFrameExclusive: 24,
    pictureFrame: 0,
    camera: work,
  );

  void expectPoint(Offset actual, Offset expected, String reason) {
    expect(actual.dx, closeTo(expected.dx, 1e-9), reason: reason);
    expect(actual.dy, closeTo(expected.dy, 1e-9), reason: reason);
  }

  /// [work]'s canvas point [point] where [picture] lays it on the paper.
  Offset onPaper(SheetPicture picture, ConteCameraWork work, Offset point) {
    final scale = picture.frame.width / work.field.width;
    return picture.frame.topLeft + (point - work.field.topLeft) * scale;
  }

  /// The colour the last fill over [point] leaves: the strata bottom to
  /// top, each one's marks in the order they print.
  int? fillAt(List<SheetMark> marks, Offset point) {
    int? seen;
    for (final layer in SheetPaintLayer.values) {
      for (final mark in marks) {
        if (mark is SheetFill &&
            mark.layer == layer &&
            mark.rect.contains(point)) {
          seen = mark.argb;
        }
      }
    }
    return seen;
  }

  test('🗣️H47: the corners\' trails print at half their ink, the frames in '
      'full (유저 2026-09-30: 「꼭짓점 궤도 좀 더 연하게.(불투명도 '
      '낮추는방식)」)', () {
    final strokes = printed([
      moving(conteCameraPan(across: 0.3, down: 0.5)),
    ]).marks.whereType<SheetStroke>();
    expect(
      strokes.where(trail),
      hasLength(4),
      reason: 'fixture: four trails',
    );
    expect(strokes.where(crossArm), isEmpty, reason: 'no cross (F-622)');
    for (final stroke in strokes) {
      expect(
        stroke.argb >>> 24,
        trail(stroke) ? 0x80 : 0xFF,
        reason: trail(stroke) ? 'a trail' : 'a frame or a cross',
      );
    }
  });

  test('🗣️H48: the rows a camera cell\'s box leaves are paper, and the box '
      'is black round its picture at the top of its rows (유저 2026-09-30: '
      '「칸은 2칸공간 차지하더라도 검은칸은 필요한 만큼만」 · 「위쪽정렬로 '
      '배치」)', () {
    final sheet = printed([moving(conteCameraPan(down: 0.4))]);
    final box = sheet.page.cells.single.pictureRect;
    final across = (metrics.pictureLeft + metrics.actionLeft) / 2;
    final border = metrics.silhouetteBorder;
    expect(
      fillAt(sheet.marks, Offset(across, (box.bottom + metrics.rowTop(2)) / 2)),
      0xFFFFFFFF,
      reason: 'under the box, in the rows the cell takes: paper',
    );
    expect(
      fillAt(sheet.marks, Offset(across, box.top + border / 2)),
      conteInkArgb,
      reason: 'the box\'s black, at the top of its rows',
    );
    expect(
      fillAt(sheet.marks, Offset(across, box.bottom - border / 2)),
      conteInkArgb,
      reason: 'and closing under its picture',
    );
    final picture = sheet.marks.whereType<SheetPicture>().single;
    expect(picture.frame.top, closeTo(box.top + border, 1e-9));
    expect(picture.frame.bottom, closeTo(box.bottom - border, 1e-9));
  });

  test('🗣️H52: an empty window is paper — no grey well — and so is what a '
      'picture leaves of its slot past its canvas (유저 2026-09-30: 「빈곳? '
      '밖공간이나 존재안하는컷의 코마가 회색표시인데, 그냥 그런거 '
      '규칙두지말고 흰색인채로」)', () {
    final sheet = printed([still(), moving(conteCameraPan(down: 0.4))]);
    expect(
      fillAt(sheet.marks, metrics.windowRect(3).center),
      0xFFFFFFFF,
      reason: 'a row no cut stands in',
    );
    expect(
      fillAt(sheet.marks, metrics.windowRect(0).center),
      0xFFFFFFFF,
      reason: 'under a still picture',
    );
    expect(
      fillAt(
        sheet.marks,
        contePictureSlot(sheet.page.cells.last, metrics).center,
      ),
      0xFFFFFFFF,
      reason: 'under a moving camera\'s picture',
    );
  });

  test('a camera that holds still writes nothing on its picture', () {
    final marks = printed([still()]).marks;
    expect(marks.whereType<SheetStroke>(), isEmpty);
    expect(
      marks.whereType<SheetWords>().where(
        (words) => words.layer == SheetPaintLayer.picture,
      ),
      isEmpty,
    );
  });

  test('the picture shows the canvas the camera sweeps, and the first key\'s '
      'frame is drawn in green and the last\'s in red, each where the '
      'picture shows it', () {
    final work = conteCameraPan(across: 0.3);
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    expect(picture.canvasRegion, work.field);
    final frames = [
      for (final stroke in marks.whereType<SheetStroke>())
        if (stroke.closed) stroke,
    ];
    expect(frames.map((frame) => frame.argb), [green, red]);
    for (final (frame, key) in [
      (frames.first, work.keys.first),
      (frames.last, work.keys.last),
    ]) {
      expect(frame.layer, SheetPaintLayer.picture);
      for (final (index, corner) in key.corners.indexed) {
        expectPoint(
          frame.points[index],
          onPaper(picture, work, corner),
          'corner $index of the ${key.label} frame',
        );
      }
    }
    expectPoint(
      frames.first.points.first,
      picture.frame.topLeft,
      'the pan starts at the swept canvas\'s left',
    );
    expectPoint(
      frames.last.points[2],
      picture.frame.bottomRight,
      'and ends at its right',
    );
  });

  test('each corner of the frame draws its own trail — four lines, never '
      'one through the middle (「궤도는 중앙이아니라 각 꼭짓점 4개 전부야」) — '
      'under the frames', () {
    final work = conteCameraPan(across: 0.3, down: 0.5);
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    final strokes = marks.whereType<SheetStroke>().toList();
    final trails = [
      for (final stroke in strokes)
        if (trail(stroke)) stroke,
    ];
    expect(trails, hasLength(4));
    for (final (corner, trail) in trails.indexed) {
      expect(trail.points, hasLength(2), reason: 'the fixture\'s, key to key');
      expectPoint(
        trail.points.first,
        onPaper(picture, work, work.keys.first.corners[corner]),
        'trail $corner starts at the first frame\'s corner $corner',
      );
      expectPoint(
        trail.points.last,
        onPaper(picture, work, work.keys.last.corners[corner]),
        'and ends at the last frame\'s',
      );
    }
    expect(
      strokes.indexWhere((stroke) => stroke.closed),
      greaterThan(strokes.lastIndexWhere(trail)),
      reason: 'the frames print over the trails',
    );
  });

  test('🎯every key draws its frame, a key between too, as the canvas draws '
      'it (I-82, 유저 2026-10-31: 「카메라레이어가 캔버스에서 키마다 '
      '보여주는거처럼 법 통일」), and its name stands inside its corner', () {
    List<Offset> frameAt(double x) => [
      Offset(x, 0),
      Offset(x + 1920, 0),
      Offset(x + 1920, 1080),
      Offset(x, 1080),
    ];
    final corners = [frameAt(0), frameAt(960), frameAt(1920)];
    final work = ConteCameraWork(
      screen: const Size(1920, 1080),
      field: const Rect.fromLTRB(0, 0, 3840, 1080),
      keys: [
        ConteCameraKey(
          corners: corners[0],
          role: CameraKeyRole.first,
          label: 'IN',
        ),
        ConteCameraKey(
          corners: corners[1],
          role: CameraKeyRole.between,
          label: 'B',
        ),
        ConteCameraKey(
          corners: corners[2],
          role: CameraKeyRole.last,
          label: 'OUT',
        ),
      ],
      trails: [
        for (var corner = 0; corner < 4; corner += 1)
          [for (final frame in corners) frame[corner]],
      ],
    );
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    final frames = [
      for (final stroke in marks.whereType<SheetStroke>())
        if (stroke.closed) stroke,
    ];
    expect(frames, hasLength(3), reason: 'a frame to each key');
    expect(frames.map((frame) => frame.argb), [
      green,
      cameraBetweenArgb,
      red,
    ]);
    for (final (index, frame) in frames.indexed) {
      for (final (corner, point) in frame.points.indexed) {
        expectPoint(
          point,
          onPaper(picture, work, corners[index][corner]),
          'key $index, corner $corner',
        );
      }
    }
    final between = marks.whereType<SheetWords>().singleWhere(
      (words) => words.text == 'B',
    );
    expectPoint(
      between.slot.topLeft,
      onPaper(picture, work, corners[1].first) + const Offset(2, 2),
      'inside its frame\'s corner',
    );
    expect(between.argb, isNot(anyOf(green, red)));
    expect(between.argb >>> 24, 0xFF, reason: 'a name in full ink (H47)');
  });

  test('🎯no key is crossed — 「콘티용지패널만 예외로 카메라 오버레이 중앙의 '
      '십자사각형 없도록. 혹시나 궤도가 온다면 궤도도 중앙에 없도록」 (F-622 — '
      '↩️every key was, at its frame\'s centre, as the canvas and the export '
      'cross it, 유저 2026-10-12) — every key framed and named, a key '
      'between\'s name the sheet\'s black (H55: 「작고 검정색으로? 그리고 그 '
      '색으로 키 색도 바꾸고」); the trails keep H47\'s light grey and run '
      'the corners, none the centre', () {
    const turn = math.pi / 6;
    List<Offset> turned(Offset centre) => [
      for (final corner in const [
        Offset(-960, -540),
        Offset(960, -540),
        Offset(960, 540),
        Offset(-960, 540),
      ])
        centre +
            Offset(
              corner.dx * math.cos(turn) - corner.dy * math.sin(turn),
              corner.dx * math.sin(turn) + corner.dy * math.cos(turn),
            ),
    ];
    final frames = [
      for (final x in const [1500.0, 2000.0, 2500.0, 3000.0])
        turned(Offset(x, 1000)),
    ];
    final work = ConteCameraWork(
      screen: const Size(1920, 1080),
      field: const Rect.fromLTRB(0, 0, 4200, 2000),
      keys: [
        ConteCameraKey(
          corners: frames[0],
          role: CameraKeyRole.first,
          label: 'A',
        ),
        ConteCameraKey(
          corners: frames[1],
          role: CameraKeyRole.between,
          label: 'S',
        ),
        ConteCameraKey(
          corners: frames[2],
          role: CameraKeyRole.between,
          label: '24f',
        ),
        ConteCameraKey(
          corners: frames[3],
          role: CameraKeyRole.last,
          label: 'OUT',
        ),
      ],
      trails: [
        for (var corner = 0; corner < 4; corner += 1)
          [for (final frame in frames) frame[corner]],
      ],
    );
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    final open = marks
        .whereType<SheetStroke>()
        .where((stroke) => !stroke.closed)
        .toList();
    expect(
      open.where(
        (stroke) => {conteInkArgb, green, red}.contains(stroke.argb),
      ),
      isEmpty,
      reason: 'no key\'s ink but on its frame and its name: no cross',
    );
    expect(
      marks.whereType<SheetStroke>().where((stroke) => stroke.closed),
      hasLength(4),
      reason: 'every key framed',
    );
    for (final name in ['S', '24f']) {
      final words = marks.whereType<SheetWords>().singleWhere(
        (words) => words.text == name,
      );
      expect(words.argb, conteInkArgb, reason: name);
      expect(
        words.size,
        6,
        reason: 'nearer the canvas\'s against its frame (유저 2026-10-12: '
            '「IN OUT 이런 글자 크니까 … 좀 더 작게」 — ↩️8)',
      );
    }
    final trails = [
      for (final stroke in open)
        if (!{conteInkArgb, green, red}.contains(stroke.argb)) stroke,
    ];
    expect(trails, hasLength(4), reason: 'fixture: the four trails');
    for (final (corner, trail) in trails.indexed) {
      expect(trail.argb, 0x805F5E5A, reason: 'a trail, as light as H47 left it');
      expect(trail.points, hasLength(frames.length));
      for (final (key, point) in trail.points.indexed) {
        expectPoint(
          point,
          onPaper(picture, work, frames[key][corner]),
          'a corner\'s trail, not the centre\'s',
        );
      }
    }
  });

  // 🗣️I-232-Q1 (유저 2026-12-22): 「궤도에 화살표같은 어디를 향하는건지
  // 알려주는 방향도 그려줄것. 꼭짓점의 궤도마다」 — and 「이 궤도 시스템은
  // 콘티용지패널이랑 정확히 동일」 (2026-10-12). What a move is called is
  // the cell's ACTION words' (I-93).
  test('each stretch the camera moves over ends in an arrowhead on every '
      'corner\'s trail, as on the canvas — and is called nothing there', () {
    final work = conteCameraPan(across: 1, moves: const [(from: 0, to: 1)]);
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    final heads = [
      for (final stroke in marks.whereType<SheetStroke>())
        if (stroke.argb == cameraArrowArgb) stroke,
    ];
    expect(heads, hasLength(4));
    for (final (corner, head) in heads.indexed) {
      final end = onPaper(picture, work, work.keys.last.corners[corner]);
      expect(head.points, hasLength(3));
      expect(head.points[1].dy, closeTo(end.dy, 1e-9));
      expect(end.dx - head.points[1].dx, closeTo(2.25, 1e-9));
    }
    expect(
      marks.whereType<SheetWords>().where((words) => words.text.contains('→')),
      isEmpty,
    );
    expect(
      printed([moving(conteCameraPan(across: 1))]).marks
          .whereType<SheetStroke>()
          .where((stroke) => stroke.argb == cameraArrowArgb),
      isEmpty,
      reason: 'a cell the camera jumps in',
    );
  });

  test('every name stands inside its frame\'s top-left corner and turns with '
      'the frame (「기운 틀의 모서리. 각도 그대로따라감」) — a name the first '
      'key has takes IN\'s green', () {
    const turn = math.pi / 6;
    List<Offset> turned(Offset centre) => [
      for (final corner in const [
        Offset(-960, -540),
        Offset(960, -540),
        Offset(960, 540),
        Offset(-960, 540),
      ])
        centre +
            Offset(
              corner.dx * math.cos(turn) - corner.dy * math.sin(turn),
              corner.dx * math.sin(turn) + corner.dy * math.cos(turn),
            ),
    ];
    final first = turned(const Offset(1500, 1000));
    final last = turned(const Offset(2500, 1000));
    final work = ConteCameraWork(
      screen: const Size(1920, 1080),
      field: const Rect.fromLTRB(0, 0, 4000, 2000),
      keys: [
        ConteCameraKey(
          corners: first,
          role: CameraKeyRole.first,
          label: 'A',
        ),
        ConteCameraKey(
          corners: last,
          role: CameraKeyRole.last,
          label: 'OUT',
        ),
      ],
      trails: [
        for (var corner = 0; corner < 4; corner += 1)
          [first[corner], last[corner]],
      ],
    );
    final marks = printed([moving(work)]).marks;
    final picture = marks.whereType<SheetPicture>().single;
    final labels = marks.whereType<SheetWords>().where(
      (words) => words.layer == SheetPaintLayer.picture,
    );
    expect(labels.map((words) => words.text), ['A', 'OUT']);
    for (final (label, corners, argb) in [
      (labels.first, first, green),
      (labels.last, last, red),
    ]) {
      expect(label.turn, closeTo(turn, 1e-9));
      expect(label.argb, argb);
      final inset =
          Offset(math.cos(turn), math.sin(turn)) * 2 +
          Offset(-math.sin(turn), math.cos(turn)) * 2;
      expectPoint(
        label.slot.topLeft,
        onPaper(picture, work, corners.first) + inset,
        '${label.text}: inside its frame\'s top-left corner, along its sides',
      );
    }
  });

  test('where its words moved under it, the picture column of that row is '
      'paper, ruled like the head — the column over all the cell\'s rows '
      'is, its box standing on it — and footed on the page\'s last row', () {
    Iterable<SheetMark> wordsRowOf(List<SheetMark> marks, double top) =>
        marks.where(
          (mark) =>
              mark.layer == SheetPaintLayer.picture &&
              switch (mark) {
                SheetFill(:final rect) || SheetRule(:final rect) =>
                  rect.bottom > top + 1e-9 &&
                      rect.right <= metrics.actionLeft,
                _ => false,
              },
        );

    final high = printed([moving(conteCameraPan(across: 0.9))]);
    final row = wordsRowOf(high.marks, metrics.rowTop(1)).toList();
    expect(
      row.whereType<SheetFill>().single.rect,
      Rect.fromLTRB(
        metrics.pictureLeft,
        metrics.rowTop(0),
        metrics.actionLeft,
        metrics.rowTop(2),
      ),
    );
    expect(row.whereType<SheetFill>().single.argb, 0xFFFFFFFF);
    expect(
      fillAt(
        high.marks,
        Offset(
          (metrics.pictureLeft + metrics.actionLeft) / 2,
          (metrics.rowTop(1) + metrics.rowTop(2)) / 2,
        ),
      ),
      0xFFFFFFFF,
      reason: 'the words\' row shows the paper',
    );
    expect(
      row.whereType<SheetRule>().map((rule) => (rule.isUpright, rule.hold)),
      [(true, SheetRuleHold.near), (true, SheetRuleHold.far)],
      reason: 'its two sides, the way the head rules the column',
    );

    final low = printed([
      still(),
      still(),
      still(),
      moving(conteCameraPan(across: 0.9)),
    ]);
    final foot = wordsRowOf(
      low.marks,
      metrics.rowTop(4),
    ).whereType<SheetRule>().where((rule) => !rule.isUpright);
    expect(
      foot.single.rect.bottom,
      closeTo(metrics.bodyBottom, 1e-9),
      reason: 'on the last row the black no longer closes the column',
    );
  });

  test('the length moves down with the words (「초수도 다음코마에 '
      '넣으면되니까」)', () {
    final sheet = printed([moving(conteCameraPan(across: 0.9))]);
    final total = sheet.marks.whereType<SheetWords>().singleWhere(
      (words) =>
          words.slot.left >= metrics.timeLeft &&
          words.slot.top >= metrics.bodyTop &&
          words.slot.top < metrics.bodyBottom &&
          words.text.isNotEmpty,
    );
    expect(total.slot.top, greaterThanOrEqualTo(metrics.rowTop(1)));
    final picture = sheet.marks.whereType<SheetPicture>().single;
    // ↩️The fixture's picture reached INTO the time column; it stops where
    // that column begins now (F-310), and the length still goes down with
    // the words it stands beside (「내려갈땐 다 같이 내려가도록하자」).
    expect(
      picture.slot.right,
      greaterThan(metrics.dialogueLeft),
      reason: 'fixture: the picture has taken the words\' columns',
    );
  });

  test('a picture renders as sharp on the paper as every window: the canvas '
      'a moving camera sweeps takes more pixels as it takes more paper', () {
    SheetPicture pictureOf(ConteCellSource cell) =>
        printed([cell]).marks.whereType<SheetPicture>().single;
    expect(contePictureRenderWidth(pictureOf(still()), metrics, 1920), 1920);
    // ↩️The pan was nine tenths of a screen: it stands in the time column at
    // a screen a window, and is laid smaller to stop before it now (F-310).
    expect(
      contePictureRenderWidth(
        pictureOf(moving(conteCameraPan(across: 0.5))),
        metrics,
        1920,
      ),
      (1920 * 1.5).round(),
      reason: 'a screen and a half, at a screen a window',
    );
    expect(
      contePictureRenderWidth(
        pictureOf(moving(conteCameraPan(across: 0.9))),
        metrics,
        1920,
      ),
      lessThan((1920 * 1.9).round()),
      reason: 'laid smaller to stay out of the time column, it takes less '
          'paper a screen',
    );
    final far = pictureOf(moving(conteCameraPan(down: 6)));
    expect(
      contePictureRenderWidth(far, metrics, 1920),
      lessThan(1920),
      reason: 'seven screens laid into four rows take less paper a screen',
    );
  });
}
