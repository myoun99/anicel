import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'brush_pressure_curve.dart';
import 'pen_trials.dart';

/// Pointer-input policy (UI-R22 #6, default flipped in UI-R22F #1).
///
/// 🚨★★★ONE SWITCH, NOT TWO (유저 2026-08-29): 「터치스크롤 on off 옵션
/// 필요없다고 생각하는데 … 어차피 터치로 그림 그리려는사람은 1핑거드로잉
/// on이고 그땐 편집으로 작동하니까. 그 외는 터치는 스크롤이고」.
///
/// What a TOUCH contact means on the timeline grids is now read off the
/// mode the user already sets:
///
/// - 1핑거 드로잉 OFF — the timeline's edit gestures (range select/move,
///   comma grips, run handles, block moves) release touch entirely, so a
///   finger pan reaches the scroll viewports uncontested: touch is the
///   timeline's SCROLL device. Picking a cell still works, because a tap
///   lands on the release.
/// - 1핑거 드로잉 ON — the finger IS the pointer and edits exactly like the
///   pen (결정 10). Scrolling is the two-finger gesture then, which the
///   user named as the cost when they asked for it.
///
/// ⛔`touchTimelineScroll` is gone, and its documented reason went with it.
/// It read 「the safety net for pens that misreport as touch — some
/// Windows/tablet drivers report styluses as touch, so touch keeps full
/// editing power」. That net is already held by the mode above: a pen that
/// arrives as touch cannot DRAW either, so its owner turns 1핑거 드로잉 on,
/// and touch is in the edit set the moment they do. A second switch for a
/// case the first one covers is a second place to get it wrong.
/// OFF (the touch-as-pen contract `tester.drag` was written under);
/// scroll-behavior suites opt into ON explicitly.
class AppInputSettings {
  const AppInputSettings({
    this.tabletService = TabletService.standard,
    this.pressureCurve = BrushPressureCurve.linear,
    this.curvesFastStrokes = true,
    this.curvesFingerStarts,
    this.penByItsReports = false,
    this.canvasRightClick = const CanvasPointerMapping(
      action: CanvasPointerAction.eyedropper,
    ),
    this.canvasWheelClick = defaultCanvasWheelClick,
    this.canvasPenTail = const CanvasPointerMapping(
      action: CanvasPointerAction.eraser,
    ),
    this.touchDragOneFinger = CanvasTouchDragAction.flip,
    this.touchDragTwoFingers = CanvasTouchDragAction.navigate,
    this.touchDragThreeFingers = CanvasTouchDragAction.brushSize,
    this.extraFingerModifier = true,
    this.fingersDecideAfter = 0.4,
    this.strokeFingerModifier = false,
    this.flipHaptics = true,
    this.autoCreateFrameOnDraw = false,
    this.navigationRotationEnabled = true,
    this.navigationModifierRotationLock = false,
    this.rotationSnapDegrees = 15,
    this.zoomSnapPercents = defaultZoomSnapPercents,
    this.zoomCeiling,
    this.toolSizes = defaultToolSizes,
    // 🗣️I-54 (유저 2026-10-16): 「기본값은 십자가로 하잿나」.
    this.drawingCursor = DrawingCursor.crosshair,
    this.cursorHand = CursorHand.right,
    this.touchIgnored = false,
    this.penTrials = const PenTrials(),
  });

  /// The finger-count drag slots (PEN-7b), all user-assignable. PEN-12
  /// #4 retired the separate control/draw MODE: drawing is simply the
  /// ONE-FINGER slot's [CanvasTouchDragAction.draw] (the old mode setting
  /// overlapped it — "손으로 그린다는 게 1핑거 드래그잖아").
  ///
  /// ⛔NO DEVICE OVERRIDES THE SLOT. Phones once had it forced to draw by a
  /// screen-size probe, and #1173 took that out: the stored slot is the whole
  /// answer on every platform ([AppInput.touchDragActionFor]), so a phone
  /// user who wants a drawing finger sets one here.
  final CanvasTouchDragAction touchDragOneFinger;
  final CanvasTouchDragAction touchDragTwoFingers;
  final CanvasTouchDragAction touchDragThreeFingers;

  /// The +1-finger modifier globally (PEN-7b): ON by default; OFF for
  /// users who dislike late fingers changing a locked gesture at all.
  final bool extraFingerModifier;

  /// How long, in seconds, the fingers down on a canvas rest before they are
  /// DECIDED — the gesture is theirs, and a finger laid after is its
  /// modifier, though none of them has moved yet. Nothing: only a move
  /// decides, however long they rest.
  ///
  /// 🗣️F-769 (유저 2027-01-01): 「손 하나 터치한채로 시간지나면 손 하나의
  /// 동작으로 진입한다 이런거. 두손가락 닿은채든 뭐든? 규칙통일해서 … 이
  /// 확정 제한시간은 설정에 옵션으로」.
  final double fingersDecideAfter;

  /// A finger resting on the glass while a stroke is drawn is the STROKE'S
  /// Shift — its 45° lock (I-61), for as long as it rests there.
  ///
  /// 🗣️I-61-Q3 (유저 2026-10-14): 「손가락도 — 다른 손가락이 닿아 있는 동안
  /// 잠긴다」, and with it 「해당 손가락 스트로크 수정자 기능 옵션으로 on off
  /// 제공. 입구 확실하게 나눠서 쓸데없이 무거워지거나 렉걸리지 않게. off하면
  /// 확실하게 제거. 기본값은 off」. ↩️Until then a late finger on a stroke
  /// meant nothing at all — a palm rest (PEN-12 #4) — and with this off it
  /// still means nothing.
  ///
  /// ⛔NOT [extraFingerModifier]: that one is ON by default and answers for
  /// the navigation gestures; this one is OFF by default and answers for
  /// strokes. One switch for both would answer two questions.
  final bool strokeFingerModifier;

  /// The flip's per-drawing haptic tick. Devices without a motor ignore
  /// the call on their own (HapticFeedback is an optional platform
  /// channel), so this is a preference rather than a capability gate.
  final bool flipHaptics;

  /// I-10: a pen-down on an EMPTY cell makes the block and draws into it,
  /// instead of refusing with 「no frame here」.
  ///
  /// 유저 2026-08-30: 「빈 칸에서 펜다운하면 블록이 생기고 그대로 그려진다」,
  /// and on the shape: 「**프레임 자동생성 on버튼** 만들게 햇던거같은데」.
  ///
  /// ⛔OFF BY DEFAULT. It changes what a press does on every empty cell in
  /// the app, and a user who has not asked for it should not find blocks
  /// appearing where they meant to say 「nothing here」.
  ///
  /// ⚠️It lives beside [touchDragOneFinger] and the pointer mappings
  /// because it answers the same kind of question — 「what does this press
  /// do」 — and because that is the one app-wide settings object with a
  /// store behind it. The CONTROL is in the tool settings panel (I-10 ②).
  final bool autoCreateFrameOnDraw;

  /// Navigate-action composition: rotation entirely off = two fingers
  /// pan+zoom only (the canvas rotate buttons/shortcut stay separate).
  final bool navigationRotationEnabled;

  /// What the modifier does to ROTATION during navigate: snap to
  /// [rotationSnapDegrees] multiples (default) or LOCK at the angle the
  /// modifier landed on (pure pan+snap-zoom).
  final bool navigationModifierRotationLock;

  /// THE rotation step — one number, not a list. 🗣️F-391 (유저 2026-10-17):
  /// 「회전 스냅은 하나만 존재가능할거같은데 그런부분도 하나만 존재하도록
  /// 알아서. 쓰기쉽게」. The modifier's twist snaps to its multiples, and the
  /// view's rotate buttons and keys step to the next one
  /// ([AppInput.stepOnTheGrid]). ↩️Those two turned a 15° of their own,
  /// whatever this said.
  final double rotationSnapDegrees;

  /// The zoom snaps (PEN-7b), a list the user edits.
  final List<double> zoomSnapPercents;

  /// 🗣️I-27 (유저 2026-09-13): 「설정 줌 스냅 근처에 최대 줌 제한기능.
  /// 100%이면 100% 넘어서 확대하지 못하게 락 거는용도. 축소는 이전처럼
  /// 자유」. The lock on zooming IN, and the display percent it holds a view
  /// under.
  ///
  /// Null while there is no lock. ↩️Two fields until F-480 — a switch, and
  /// the number KEPT while it was off, for the row in the settings window
  /// to hold dimmed (I-27-Q1: 「끄면 칸은 회색으로 자리만」). The row is a
  /// list of at most one now (유저 2026-10-26: 「리스트 팝오버로 없음이랑
  /// 항목하나 100 이렇게 두고 고르게하도록」), and nothing stands dimmed in
  /// it to keep a number for.
  ///
  /// WHERE it holds is not this object's to say. The answers were 「그리기
  /// 캔버스만」 (I-27-Q1) and, there, 「화면에 맞추기도 최대 줌에서 멈춘다」
  /// (I-27-Q2): the drawing canvas reads this for the view under it, and
  /// no other document view does.
  ///
  /// ⛔ITS KEY IS NOT `zoomCeilingPercent`. Until F-480 that key held the
  /// number kept while the lock was OFF — 100 in every file that had ever
  /// been saved — so the one number reading that key read every such file
  /// as locked at 100% (F-490, 유저 2026-10-27: 「최대 줌 잠금, 100%인상태인데
  /// 기본값 아무것도 없도록」). A key no earlier file wrote reads them as no
  /// lock, with no code that reads the earlier shape (no production data).
  final double? zoomCeiling;

  /// The tool size panel's rack (I-2): the sizes it shows as buttons, the
  /// stops the size bar's ± walk (F-325) and where a held size drag catches
  /// (F-391) — a list the user edits, smallest first, each size once.
  ///
  /// 🗣️I-170 (유저 2026-11-13): 「도구 브러시크기 프리셋패널, 슬슬
  /// 추가/삭제버튼 추가」. ↩️A const list in the panel
  /// (`ToolSizePresetPanel.presets`), the same for everyone.
  final List<double> toolSizes;

  /// The rack the app starts with, as the screenshot on I-2 draws it: dense
  /// at the low end, where a pen actually lives, and coarse above it.
  ///
  /// ⛔A LIST, NOT A FORMULA. It is read off the reference the user gave
  /// (「무조건 스샷 참고」) rather than generated from a ratio, because the
  /// steps are not one ratio — 0.7→1→1.5 is finer than 1200→1500→1700, and
  /// a curve fitted to both would miss every value at one end.
  static const List<double> defaultToolSizes = [
    0.7,
    1,
    1.5,
    2,
    2.5,
    3,
    4,
    5,
    6,
    7,
    8,
    10,
    12,
    15,
    17,
    20,
    25,
    30,
    40,
    50,
    60,
    70,
    80,
    100,
    120,
    150,
    170,
    200,
    250,
    300,
    400,
    500,
    600,
    700,
    800,
    1000,
    1200,
    1500,
    1700,
    2000,
  ];

  /// PEN-15: 10/25 joined so a sub-50% view has nearby snaps (the
  /// modifier constraint glues the CURRENT zoom to the nearest entry —
  /// with 50 as the floor, engaging at 30% read as "reset to 50%").
  ///
  /// 🗣️F-391 (유저 2026-10-17): 「줌 스냅 저번 기본 캔버스 줌 되도록 800
  /// 1600% 이런거 추가해주고」 — the zoom buttons multiplied by 1.25 up to
  /// the view's 1600% before they walked this list (I-19), and the list
  /// stopped at 400. It reaches the view's end again.
  static const List<double> defaultZoomSnapPercents = [
    10,
    25,
    50,
    75,
    100,
    125,
    150,
    200,
    300,
    400,
    800,
    1600,
  ];

  /// The PREVIOUS default lists (PEN-15): stored settings that still
  /// match one of these upgrade to the current default on load — only a
  /// user-customized list persists as-is.
  static const List<List<double>> legacyZoomSnapDefaults = [
    [50, 75, 100, 125, 150, 200, 300, 400],
    [10, 25, 50, 75, 100, 125, 150, 200, 300, 400],
  ];

  /// What the wheel click does on the canvas until someone maps it.
  ///
  /// 🗣️I-15 (유저 2026-09-11): 「기본값을 휠클릭이 아니라 스페이스바로 이동」,
  /// then 「휠클릭은 왜 남아있는거지? 잔재 삭제해주고」 — it went to `none`,
  /// the held Space being the pan's default.
  /// 🗣️I-183 (유저 2026-11-30): 「지금 캔버스 휠클릭 기본값 없음인데
  /// 손바닥으로 두자. 설정쪽 말하는것임」 — it is the pan again, beside the
  /// held Space. The settings files that kept the old default follow it
  /// (`AppInputSettingsStore`).
  static const CanvasPointerMapping defaultCanvasWheelClick =
      CanvasPointerMapping(action: CanvasPointerAction.pan);

  /// The TEST-CORPUS baseline (see test/flutter_test_config.dart): the
  /// corpus was written under touch-as-pen — timeline touch EDITS and
  /// canvas touch DRAWS. Product defaults differ (scroll/control); the
  /// suites asserting those opt in explicitly. Every test that mutates
  /// [AppInput.settings] must tearDown-reset to THIS, never to
  /// `AppInputSettings()`.
  ///
  /// The corpus was written, too, while the drawing tools wore the tip's
  /// outline and nothing else (I-54 came later), so it starts from that —
  /// and while a line went straight from a point to the next (F-749 came
  /// later): what it asks is where a line's dabs stand between two points.
  static const AppInputSettings testCorpusBaseline = AppInputSettings(
    touchDragOneFinger: CanvasTouchDragAction.draw,
    drawingCursor: DrawingCursor.brush,
    curvesFastStrokes: false,
  );

  /// The canvas mapping for the RIGHT-CLICK bit (PEN-7a): pen side/
  /// barrel button, S-Pen button, mouse right button — one row for all.
  final CanvasPointerMapping canvasRightClick;

  /// The canvas mapping for the WHEEL/MIDDLE bit: pen upper button,
  /// mouse wheel click.
  final CanvasPointerMapping canvasWheelClick;

  /// The canvas mapping for the pen's TAIL — the eraser end of pens that
  /// have one (Wacom Pro Pen 2/3, Surface Pen, and other desktop-tablet
  /// pens; Apple Pencil and the S Pen have no tail at all).
  ///
  /// Unlike the other two rows this one is not a button but a STATE: it
  /// engages while the pen is turned tail-down and springs back when it
  /// is turned upright, so a single flip covers a whole erasing pass
  /// instead of re-arming per stroke. The tail is only visible at all
  /// through the Raw Input HID observer ([PenSidecars.freshInverted]).
  final CanvasPointerMapping canvasPenTail;

  /// The pen pressure RESPONSE (PEN-3, cross-platform): what a reading of
  /// the pen becomes before any brush sees it — input across, output up,
  /// a graph edited as a brush's own curves are. The straight line (the
  /// default) passes every reading through untouched; a point pulled up
  /// is a softer pen (a light touch already reads strong), one pulled down
  /// a harder one. Applied wherever normalized pressure enters the brush
  /// pipeline — OS pointer and Wintab sidecar alike.
  ///
  /// 🗣️F-480 (유저 2026-10-26): 「필압곡선은 클튜처럼 그래프창으로」.
  /// ↩️It was one exponent — output = input^gamma — on a soft↔hard bar.
  final BrushPressureCurve pressureCurve;

  /// Whether a stroke's line is curved through the pen's points as Clip
  /// Studio curves it (`StrokeCurve`) or goes straight from each to the next,
  /// read as each stroke begins.
  ///
  /// 🗣️F-749-Q1 (유저 2026-12-26): 「설정으로 고르게」. On as it comes —
  /// F-749-Q2 (유저 2026-12-31): 「처음부터 켜두자」, shown the same points
  /// drawn here and in Clip Studio. ↩️「기본끔」 till then.
  ///
  /// ⛔NOT the stabilizer: that one steadies a hand that trembles, a brush's
  /// own (`BrushCorrection`); this moves no point the pen gave.
  final bool curvesFastStrokes;

  /// Whether the start of a finger's stroke is laid along an arc in place of
  /// the samples the device gives there (`_Landing`), as somebody chose it —
  /// null till they do, and the device's own answer then
  /// ([curvesFingerStartsHere]).
  ///
  /// 🗣️유저 2026-12-31 (card the-fingers-opening-is-a-choice): 「이걸
  /// 적용하는걸 옵션으로 두고싶어. 지금 적용대상만 기본켬이고 그 외는 끔.
  /// 끔이면 이런 보정코드 없이 클린하게 되는게 목표. 즉 전처럼 직선되버리는
  /// 코드」.
  ///
  /// ⚠️Only a choice is kept: a settings file that came from another device
  /// brings that one's no further.
  final bool? curvesFingerStarts;

  /// Where they are curved till somebody chooses: on iOS.
  ///
  /// 🗣️★THE ONE PLACE THE LAW DIVIDES BY DEVICE (유저 2026-12-03, F-611-Q2
  /// 「아이폰·아이패드 손가락만」: 「대가가 크고 대상이 좁은데 비해 손해보는
  /// 대상이 너무 많음. 아이폰의 결함이니 ios에만 적용」). The arc holds the
  /// line back at every stroke's start, and a platform whose samples are the
  /// hand's from the press on would pay that for a shape it already has.
  /// ⛔Against 「전플랫폼 최대한 통일」 (유저 2026-11-24) by the user's own
  /// word: the arc and its laying are one code, and only who gets it unasked
  /// is said here.
  static bool get curvesFingerStartsHere =>
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether they are: as chosen, or as this device has it.
  bool get fingerStartsAreCurved =>
      curvesFingerStarts ?? curvesFingerStartsHere;

  /// Whether a pen's line goes by its tablet's own reports, where its driver
  /// says the pen some reports late (native/pen own_reports.rs) — where there
  /// are such reports to go by ([penReportsAreRead]).
  ///
  /// 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses):
  /// 「우리는 그런거조차 극복해서 펜을 1자리ms대로 가고싶긴해. 뭐든 극한으로해서」.
  /// 🗣️유저 2026-12-28: 「일단은 설정에 두기로하자. 실험적 기능이라는 툴팁
  /// 다는식으로. 뭘 하는건지 투명하게 툴팁 표시하고. 기본off로하고」. ↩️Till
  /// then a [PenTrial] of the debug window's, in the builds made on 유저's
  /// own machine alone.
  final bool penByItsReports;

  /// Whether a tablet's own reports are read here at all: Windows alone.
  static bool get penReportsAreRead =>
      defaultTargetPlatform == TargetPlatform.windows;

  /// Whether a pen's line does go by them: never where none are read — a
  /// settings file may be another machine's.
  bool get penGoesByItsReports => penReportsAreRead && penByItsReports;

  /// The pen SPEED that reads as 100% input, in canvas pixels per second.
  ///
  /// A brush with a 速度 curve asks "how fast is the pen moving, as 0..1",
  /// and that ratio needs a ceiling. This is it: at this many px/s the input
  /// is 1.0, and anything faster is 1.0 as well. No file format stores a
  /// maximum speed — Clip Studio's 速度 effector carries a curve and a
  /// minimum, never a ceiling.
  ///
  /// 🗣️F-480-Q1 (유저 2026-10-27): 「없앤다 — 기준은 앱이 고정(2000 px/s)」 —
  /// Clip Studio has no app-wide speed setting either, only each brush's
  /// curve. ↩️It was a SETTING in Preferences ▸ Input (유저 확정 2026-09-08:
  /// no file format gives the ceiling, so the user owns it).
  ///
  /// ⚠️CANVAS pixels, not screen pixels, so the same hand movement reads as
  /// the same speed at any zoom and a replayed stroke draws what it drew.
  static const double speedReferencePixelsPerSecond = 2000.0;

  /// Which tablet backend feeds pen data (PEN-2, the CSP-style dual
  /// service — Windows only; other platforms ignore it):
  /// - [TabletService.standard] (the DEFAULT): the OS pointer pipeline
  ///   exactly as today.
  /// - [TabletService.wintab]: the Wintab sidecar additionally streams
  ///   the DRIVER's pressure/tilt and overrides brush pressure — the
  ///   escape hatch for drivers whose OS path misreports the pen.
  final TabletService tabletService;

  /// The cursor the drawing tools wear on the canvas.
  final DrawingCursor drawingCursor;

  /// The hand the tools are held in — their glyphs and the cursors drawn of
  /// them mirrored for the left.
  final CursorHand cursorHand;

  /// Every finger on the glass is nobody's — not a stroke, not a pan, not
  /// a press on a button.
  ///
  /// 🗣️I-124 (유저 2026-10-22): 「터치 존재하는 태블릿으로 사용시, 키보드 써서
  /// 터치 쓸일없는데 터치가 쓸데없이 작동해서 방해하는 일이 있음. 그럴때를 위해
  /// 모든 터치입력 무시하는 옵션」. The fingers stay out at the one door the
  /// platform's pointers come in by (`UiScaleBinding`), so no reader of a
  /// pointer's kind has to ask this again. OFF by default.
  final bool touchIgnored;

  /// What is tried of the pen, each where it is to be had ([PenTrial.here]).
  final PenTrials penTrials;

  static const Object _unset = Object();

  AppInputSettings copyWith({
    TabletService? tabletService,
    BrushPressureCurve? pressureCurve,
    bool? curvesFastStrokes,
    bool? curvesFingerStarts,
    bool? penByItsReports,
    CanvasPointerMapping? canvasRightClick,
    CanvasPointerMapping? canvasWheelClick,
    CanvasPointerMapping? canvasPenTail,
    CanvasTouchDragAction? touchDragOneFinger,
    CanvasTouchDragAction? touchDragTwoFingers,
    CanvasTouchDragAction? touchDragThreeFingers,
    bool? extraFingerModifier,
    double? fingersDecideAfter,
    bool? strokeFingerModifier,
    bool? flipHaptics,
    bool? autoCreateFrameOnDraw,
    bool? navigationRotationEnabled,
    bool? navigationModifierRotationLock,
    double? rotationSnapDegrees,
    List<double>? zoomSnapPercents,
    Object? zoomCeiling = _unset,
    List<double>? toolSizes,
    DrawingCursor? drawingCursor,
    CursorHand? cursorHand,
    bool? touchIgnored,
    PenTrials? penTrials,
  }) => AppInputSettings(
    tabletService: tabletService ?? this.tabletService,
    pressureCurve: pressureCurve ?? this.pressureCurve,
    curvesFastStrokes: curvesFastStrokes ?? this.curvesFastStrokes,
    curvesFingerStarts: curvesFingerStarts ?? this.curvesFingerStarts,
    penByItsReports: penByItsReports ?? this.penByItsReports,
    canvasRightClick: canvasRightClick ?? this.canvasRightClick,
    canvasWheelClick: canvasWheelClick ?? this.canvasWheelClick,
    canvasPenTail: canvasPenTail ?? this.canvasPenTail,
    touchDragOneFinger: touchDragOneFinger ?? this.touchDragOneFinger,
    touchDragTwoFingers: touchDragTwoFingers ?? this.touchDragTwoFingers,
    touchDragThreeFingers: touchDragThreeFingers ?? this.touchDragThreeFingers,
    extraFingerModifier: extraFingerModifier ?? this.extraFingerModifier,
    fingersDecideAfter: fingersDecideAfter ?? this.fingersDecideAfter,
    strokeFingerModifier: strokeFingerModifier ?? this.strokeFingerModifier,
    flipHaptics: flipHaptics ?? this.flipHaptics,
    autoCreateFrameOnDraw: autoCreateFrameOnDraw ?? this.autoCreateFrameOnDraw,
    navigationRotationEnabled:
        navigationRotationEnabled ?? this.navigationRotationEnabled,
    navigationModifierRotationLock:
        navigationModifierRotationLock ?? this.navigationModifierRotationLock,
    rotationSnapDegrees: rotationSnapDegrees ?? this.rotationSnapDegrees,
    zoomSnapPercents: zoomSnapPercents ?? this.zoomSnapPercents,
    // ⚠️Through `num`: the parameter is untyped so that null can mean
    // 「take the lock off」, and a whole number written `150` arrives as an
    // int.
    zoomCeiling: identical(zoomCeiling, _unset)
        ? this.zoomCeiling
        : (zoomCeiling as num?)?.toDouble(),
    toolSizes: toolSizes ?? this.toolSizes,
    drawingCursor: drawingCursor ?? this.drawingCursor,
    cursorHand: cursorHand ?? this.cursorHand,
    touchIgnored: touchIgnored ?? this.touchIgnored,
    penTrials: penTrials ?? this.penTrials,
  );

  Map<String, dynamic> toJson() => {
    'tabletService': tabletService.name,
    'pressureCurve': pressureCurve.toJson(),
    'curvesFastStrokes': curvesFastStrokes,
    'curvesFingerStarts': curvesFingerStarts,
    'penByItsReports': penByItsReports,
    'canvasRightClick': canvasRightClick.toJson(),
    'canvasWheelClick': canvasWheelClick.toJson(),
    'canvasPenTail': canvasPenTail.toJson(),
    'touchDragOneFinger': touchDragOneFinger.name,
    'touchDragTwoFingers': touchDragTwoFingers.name,
    'touchDragThreeFingers': touchDragThreeFingers.name,
    'extraFingerModifier': extraFingerModifier,
    'fingersDecideAfter': fingersDecideAfter,
    'strokeFingerModifier': strokeFingerModifier,
    'flipHaptics': flipHaptics,
    'autoCreateFrameOnDraw': autoCreateFrameOnDraw,
    'navigationRotationEnabled': navigationRotationEnabled,
    'navigationModifierRotationLock': navigationModifierRotationLock,
    'rotationSnapDegrees': rotationSnapDegrees,
    'zoomSnapPercents': zoomSnapPercents,
    'zoomCeiling': zoomCeiling,
    'toolSizes': toolSizes,
    'drawingCursor': drawingCursor.name,
    'cursorHand': cursorHand.name,
    'touchIgnored': touchIgnored,
    'penTrials': penTrials.toJson(),
  };

  /// The rack a settings file holds, as it was left — an empty one
  /// included: only a file that holds no rack reads as the one the app
  /// starts with. A size at nothing or below it, or no number at all, is a
  /// file somebody edited by hand, and is left off.
  static List<double> _toolSizesFrom(Object? stored) => switch (stored) {
    final List<Object?> sizes => [
      for (final size in sizes)
        if (size is num && size > 0 && size.isFinite) size.toDouble(),
    ],
    _ => defaultToolSizes,
  };

  static AppInputSettings fromJson(
    Map<String, dynamic> json,
  ) => AppInputSettings(
    tabletService:
        TabletService.values.asNameMap()[json['tabletService']] ??
        TabletService.standard,
    pressureCurve: json['pressureCurve'] == null
        ? BrushPressureCurve.linear
        : BrushPressureCurve.fromJson(json['pressureCurve']),
    curvesFastStrokes: json['curvesFastStrokes'] as bool? ?? true,
    curvesFingerStarts: json['curvesFingerStarts'] as bool?,
    penByItsReports: json['penByItsReports'] as bool? ?? false,
    canvasRightClick: CanvasPointerMapping.fromJson(
      json['canvasRightClick'],
      fallback: const CanvasPointerMapping(
        action: CanvasPointerAction.eyedropper,
      ),
    ),
    canvasWheelClick: CanvasPointerMapping.fromJson(
      json['canvasWheelClick'],
      fallback: defaultCanvasWheelClick,
    ),
    canvasPenTail: CanvasPointerMapping.fromJson(
      json['canvasPenTail'],
      fallback: const CanvasPointerMapping(action: CanvasPointerAction.eraser),
    ),
    touchDragOneFinger:
        CanvasTouchDragAction.values.asNameMap()[json['touchDragOneFinger']] ??
        CanvasTouchDragAction.flip,
    touchDragTwoFingers:
        CanvasTouchDragAction.values.asNameMap()[json['touchDragTwoFingers']] ??
        CanvasTouchDragAction.navigate,
    touchDragThreeFingers:
        CanvasTouchDragAction.values
            .asNameMap()[json['touchDragThreeFingers']] ??
        CanvasTouchDragAction.brushSize,
    extraFingerModifier: json['extraFingerModifier'] as bool? ?? true,
    fingersDecideAfter: (json['fingersDecideAfter'] as num?)?.toDouble() ?? 0.4,
    strokeFingerModifier: json['strokeFingerModifier'] as bool? ?? false,
    flipHaptics: json['flipHaptics'] as bool? ?? true,
    autoCreateFrameOnDraw: json['autoCreateFrameOnDraw'] as bool? ?? false,
    navigationRotationEnabled:
        json['navigationRotationEnabled'] as bool? ?? true,
    navigationModifierRotationLock:
        json['navigationModifierRotationLock'] as bool? ?? false,
    rotationSnapDegrees:
        (json['rotationSnapDegrees'] as num?)?.toDouble() ?? 15,
    zoomSnapPercents: _upgradedList(
      _doubleList(json['zoomSnapPercents'], defaultZoomSnapPercents),
      legacyDefaults: legacyZoomSnapDefaults,
      current: defaultZoomSnapPercents,
    ),
    zoomCeiling: _zoomCeilingFrom(json['zoomCeiling']),
    toolSizes: _toolSizesFrom(json['toolSizes']),
    drawingCursor:
        DrawingCursor.values.asNameMap()[json['drawingCursor']] ??
        DrawingCursor.crosshair,
    cursorHand:
        CursorHand.values.asNameMap()[json['cursorHand']] ?? CursorHand.right,
    touchIgnored: json['touchIgnored'] as bool? ?? false,
    penTrials: PenTrials.fromJson(json['penTrials']),
  );

  @override
  bool operator ==(Object other) =>
      other is AppInputSettings &&
      other.tabletService == tabletService &&
      other.pressureCurve == pressureCurve &&
      other.curvesFastStrokes == curvesFastStrokes &&
      other.curvesFingerStarts == curvesFingerStarts &&
      other.penByItsReports == penByItsReports &&
      other.canvasRightClick == canvasRightClick &&
      other.canvasWheelClick == canvasWheelClick &&
      other.canvasPenTail == canvasPenTail &&
      other.touchDragOneFinger == touchDragOneFinger &&
      other.touchDragTwoFingers == touchDragTwoFingers &&
      other.touchDragThreeFingers == touchDragThreeFingers &&
      other.extraFingerModifier == extraFingerModifier &&
      other.fingersDecideAfter == fingersDecideAfter &&
      other.strokeFingerModifier == strokeFingerModifier &&
      other.flipHaptics == flipHaptics &&
      other.autoCreateFrameOnDraw == autoCreateFrameOnDraw &&
      other.navigationRotationEnabled == navigationRotationEnabled &&
      other.navigationModifierRotationLock == navigationModifierRotationLock &&
      other.rotationSnapDegrees == rotationSnapDegrees &&
      listEquals(other.zoomSnapPercents, zoomSnapPercents) &&
      other.zoomCeiling == zoomCeiling &&
      listEquals(other.toolSizes, toolSizes) &&
      other.drawingCursor == drawingCursor &&
      other.cursorHand == cursorHand &&
      other.touchIgnored == touchIgnored &&
      other.penTrials == penTrials;

  @override
  int get hashCode => Object.hashAll([
    tabletService,
    pressureCurve,
    curvesFastStrokes,
    curvesFingerStarts,
    penByItsReports,
    canvasRightClick,
    canvasWheelClick,
    canvasPenTail,
    touchDragOneFinger,
    touchDragTwoFingers,
    touchDragThreeFingers,
    extraFingerModifier,
    fingersDecideAfter,
    strokeFingerModifier,
    flipHaptics,
    autoCreateFrameOnDraw,
    navigationRotationEnabled,
    navigationModifierRotationLock,
    rotationSnapDegrees,
    Object.hashAll(zoomSnapPercents),
    zoomCeiling,
    Object.hashAll(toolSizes),
    drawingCursor,
    cursorHand,
    touchIgnored,
    penTrials,
  ]);
}

/// The numbers a settings file lists, or [fallback] where it lists none.
List<double> _doubleList(Object? json, List<double> fallback) {
  if (json is! List) {
    return fallback;
  }
  final values = <double>[
    for (final entry in json)
      if (entry is num) entry.toDouble(),
  ];
  return values.isEmpty ? fallback : values;
}

/// PEN-15: a stored list that still matches a PREVIOUS default swaps to
/// the current default — expanded defaults reach existing settings
/// files while genuinely customized lists persist untouched.
List<double> _upgradedList(
  List<double> stored, {
  required List<List<double>> legacyDefaults,
  required List<double> current,
}) {
  for (final legacy in legacyDefaults) {
    if (listEquals(stored, legacy)) {
      return current;
    }
  }
  return stored;
}

/// The zoom's lock a settings file holds: one at nothing, or below it, is
/// a file somebody edited by hand, and no lock.
double? _zoomCeilingFrom(Object? stored) => switch (stored) {
  final num percent when percent > 0 && percent.isFinite =>
    percent.toDouble(),
  _ => null,
};

/// The tablet backend choice (PEN-2). CSP's '사용할 태블릿 서비스'
/// analogue: standard = the OS pointer path ('Tablet PC'), wintab = the
/// driver-direct sidecar.
enum TabletService { standard, wintab }

/// The cursor the drawing tools wear on the canvas (I-54).
///
/// 🗣️유저 2026-09-30 (I-54): 「브러시 커서, 여러 커서 옵션으로 고를수있게.
/// 지금처럼 브러시커서, 펜 커서(크기고정, 펜 모양 아이콘, os커서를 바꿈으로서
/// 앱이랑 관계없이 빠르게), 십자커서(크기고정, 동일하게 os커서 바꿈) 이렇게
/// 세개」 — one for every drawing tool, in Preferences (I-54-Q1: 「환경설정 ›
/// 표시 — 하나로」). In the order the user named them, which is the row's.
enum DrawingCursor {
  /// The outline of the tip, drawn by the app: its size, roundness and angle
  /// as the stroke will lay them.
  brush,

  /// A pen of one size, its point where the stroke starts.
  pen,

  /// A crosshair of one size, the system's own.
  crosshair,

  /// No cursor at all: the system shows none over the canvas, and the app
  /// draws none. 🗣️H80 (유저 2026-11-24): 「커서 설정 없음도 가능하게」 —
  /// after the three, in the row the three are in.
  none,
}

/// The hand the drawing tools are held in (I-192).
///
/// 🗣️유저 2026-12-03 (I-192): 「커서설정쪽에 왼손잡이용 커서 방향 반전
/// 넣고싶음. 적용하면 브러시도구같은게 지금 왼쪽방향인데 좌우반전되서
/// 오른쪽방향됨. 실제 보이는 커서도 물론 반전. 이는 알아서 통일.」 — ONE value:
/// every glyph of a tool held in the hand and every cursor drawn of one read
/// it (`heldIn`), none flips on its own.
enum CursorHand {
  /// As the icons are drawn: the tool's point to the lower left.
  right,

  /// Mirrored: the point to the lower right.
  left;

  /// Whether a tool held in this hand is drawn mirrored.
  bool get mirrors => this == left;
}

/// What a STANDARD secondary input does on the CANVAS (PEN-7a) — the
/// app's one in-house mapping layer. Everywhere else follows the
/// driver/OS meaning of the input untouched; on canvas the user assigns
/// it. Pen side/barrel buttons, the S-Pen button and the mouse right
/// button all arrive as the SAME right-click bit, so one row governs
/// them all (and the wheel/upper-button bit gets its own row).
/// [undo]/[redo] are ONE-SHOT actions (PEN-11): they fire once at the
/// press — and on a hover BUTTON press for pens that report it — so the
/// pen can undo even while S-Pen hover palm-rejection blocks all touch.
enum CanvasPointerAction { eyedropper, eraser, pan, undo, redo, none }

/// What happens when the held mapping ends (PEN-7a): the hold
/// temporarily SWITCHES THE TOOL (the shared tool-switch path — cursor,
/// panels and per-tool settings all follow for free); release either
/// springs back to the original tool (the default) or keeps the
/// switched tool armed.
enum CanvasPointerRelease { returnToTool, keep }

/// One canvas mapping row: the action plus its release behavior.
class CanvasPointerMapping {
  const CanvasPointerMapping({
    required this.action,
    this.release = CanvasPointerRelease.returnToTool,
  });

  final CanvasPointerAction action;
  final CanvasPointerRelease release;

  CanvasPointerMapping copyWith({
    CanvasPointerAction? action,
    CanvasPointerRelease? release,
  }) => CanvasPointerMapping(
    action: action ?? this.action,
    release: release ?? this.release,
  );

  Map<String, dynamic> toJson() => {
    'action': action.name,
    'release': release.name,
  };

  static CanvasPointerMapping fromJson(
    Object? json, {
    required CanvasPointerMapping fallback,
  }) {
    if (json is! Map) {
      return fallback;
    }
    return CanvasPointerMapping(
      action:
          CanvasPointerAction.values.asNameMap()[json['action']] ??
          fallback.action,
      release:
          CanvasPointerRelease.values.asNameMap()[json['release']] ??
          fallback.release,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CanvasPointerMapping &&
      other.action == action &&
      other.release == release;

  @override
  int get hashCode => Object.hash(action, release);
}

/// The drag action a finger-count slot performs on canvas (PEN-7b) —
/// every slot is user-assignable; the action owns its axes AND its
/// +1-finger modifier meaning, so reassignment carries both.
enum CanvasTouchDragAction {
  /// 파라파라: horizontal = previous/next DRAWING (the plain-arrow
  /// actions), vertical = layer up/down. Modifier = one-frame steps.
  flip,

  /// Pan+zoom+rotate (one finger degrades to pan-only naturally).
  /// Modifier = constrain: zoom snaps to the list; rotation snaps or
  /// locks per [AppInputSettings.navigationModifierRotationLock].
  navigate,

  /// Vertical = brush size (horizontal deliberately unmapped). Modifier
  /// = snap to the size list.
  brushSize,

  /// ONE-FINGER slot only (PEN-12 #4): the finger draws like the pen —
  /// the old control/draw mode setting collapsed into this. No modifier:
  /// a COMMITTED stroke ignores extra fingers entirely (palm/habit must
  /// never vanish a live line); two fingers landing together before the
  /// stroke commits still navigate.
  draw,

  none,
}

/// The LIVE input policy (the accent-settings pattern): the app root
/// rebuilds off the notifier; the session restores/persists it.
abstract final class AppInput {
  static final ValueNotifier<AppInputSettings> settings =
      ValueNotifier<AppInputSettings>(const AppInputSettings());

  /// The drag action assigned to a finger-count slot (3+ fingers share
  /// the three-finger slot) — **the stored setting**, unless a host answers
  /// the one-finger slot itself (`oneFinger`, below).
  ///
  /// ⛔**THE APP DOES NOT ASK WHAT DEVICE IT IS ON** (유저 확정 2026-08-22):
  /// 「아이폰이면 강제 터치그리기같은거 없애. **기종 묻지말고 그냥 핑거
  /// 모드따라가도록**」.
  ///
  /// There used to be a capability rule here: iOS below a physical-size
  /// threshold had no pen, so the one-finger slot was FORCED to draw no
  /// matter what the user had chosen. Three things were wrong with it. It
  /// measured hardware to guess an intent the user states directly one
  /// screen away. It made the setting silently inert on one platform, so a
  /// user who set one finger to navigate watched it not happen and had no
  /// way to find out why. And it needed a debug override to be testable at
  /// all, which is the shape of a rule that cannot be reasoned about
  /// locally.
  ///
  /// ⇒ the mode is the whole answer, everywhere. A phone user who wants a
  /// drawing finger sets a drawing finger.
  ///
  /// [oneFinger] is a HOST's own answer for the one-finger slot — null is
  /// the user's. ⚠️Not a device question, which the paragraph above
  /// retired: it is a panel with nothing to draw on. 🗣️I-14 (유저
  /// 2026-09-11): 「뷰어패널은 기본적으로 드로잉모드 존재안하니 한손가락
  /// 핑거시 팬」 — the media viewer says navigate, and the tool door below
  /// ([toolAcceptsPointer]) takes the same answer, so a finger there pans
  /// AND drives no tool.
  static CanvasTouchDragAction touchDragActionFor(
    int fingerCount, {
    CanvasTouchDragAction? oneFinger,
  }) {
    final value = settings.value;
    if (fingerCount <= 1) {
      return oneFinger ?? value.touchDragOneFinger;
    }
    if (fingerCount == 2) {
      return value.touchDragTwoFingers;
    }
    return value.touchDragThreeFingers;
  }

  /// Whether a single finger DRAWS on canvas (PEN-12 #4 — the retired
  /// control/draw mode's replacement question).
  static bool get touchDraws => touchDrawsFor(null);

  /// [touchDraws] under a host's own one-finger answer — see
  /// [touchDragActionFor]. Null asks the user's slot.
  static bool touchDrawsFor(CanvasTouchDragAction? oneFinger) =>
      touchDragActionFor(1, oneFinger: oneFinger) ==
      CanvasTouchDragAction.draw;

  /// Whether a pointer of [kind] may DRIVE A CANVAS TOOL at all (TS9).
  ///
  /// 유저 법: *"드로잉모드가 아닌이상은 툴이 작동하면 안되지"* — with the
  /// one-finger slot on flip (or pan, or brush size), a finger is
  /// navigating, and a tool acting on it is a bug no matter which tool.
  ///
  /// ⛔This is the ONE door. [touchDraws] was already the law, but only the
  /// painting stroke, the camera frame and the draw-refused notice asked
  /// it — so every tool input layer written afterwards (the selection /
  /// cut / shape-fill / move drag, the eyedropper and stamp tap layer, the
  /// guide handles) took fingers in flip mode. Ask THIS from every such
  /// layer, and a tool added later inherits the answer instead of having to
  /// remember the question.
  ///
  /// ⚠️Callers must DECLINE quietly (return from the handler) rather than
  /// swallowing the pointer: the panel's gesture layer is an ancestor and
  /// owns the touch, and it can only win if the event still reaches it.
  ///
  /// [oneFinger] is the host's own one-finger answer ([touchDragActionFor]):
  /// the door asks the SAME slot the host's gesture layer navigates by, so
  /// the two can never both take one finger.
  static bool toolAcceptsPointer(
    PointerDeviceKind kind, {
    CanvasTouchDragAction? oneFinger,
  }) => kind != PointerDeviceKind.touch || touchDrawsFor(oneFinger);

  /// Whether Flutter will tell us when this pointer LEAVES.
  ///
  /// `MouseRegion`'s enter/exit come from `MouseTracker.updateWithEvent`,
  /// which returns immediately for every kind that is not mouse or
  /// stylus. So for touch, trackpad, `unknown` and `invertedStylus` — the
  /// pen's tail, which this app maps to the eraser — no exit is ever
  /// delivered, and anything that clears itself on exit ALONE never
  /// clears at all.
  ///
  /// ⚠️Named for the MECHANISM, not for hovering. A pen tail physically
  /// hovers and still gets no exit, so a predicate called "hovers" would
  /// answer true for it and leave exactly half the bug in place. This is
  /// Flutter's set and it has to stay Flutter's set.
  static bool pointerReportsItsOwnExit(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.stylus;

  /// The same law for a `GestureDetector`, which needs it BEFORE the arena
  /// rather than inside a handler.
  ///
  /// 🚨A recognizer that has already won cannot hand the gesture back: an
  /// early return in `onPanStart` would leave the control dead AND the flip
  /// undone, which is worse than the bug. `supportedDevices` keeps the
  /// recognizer out of the arena entirely for a finger, so the ancestor
  /// (pan/flip) takes it cleanly — the same "decline, do not swallow" the
  /// `Listener` layers get for free.
  ///
  /// Null when every device is welcome, because that is what
  /// `GestureDetector` wants for "no restriction".
  static Set<PointerDeviceKind>? get toolPointerDevices => touchDraws
      ? null
      : const {
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.unknown,
        };

  /// Nearest-value snapping against a list (PEN-7b) — shared by the
  /// navigate constraints (the zoom snaps) and the brush-size drag (the tool
  /// size panel's rack, F-391).
  static double snapToList(double value, List<double> snaps) {
    if (snaps.isEmpty) {
      return value;
    }
    var best = snaps.first;
    for (final candidate in snaps) {
      if ((candidate - value).abs() < (best - value).abs()) {
        best = candidate;
      }
    }
    return best;
  }

  /// The next entry past [value] in [snaps], [up] or down — null when none
  /// lies that way, so the ends of the list are where a step stops.
  ///
  /// 🗣️I-19 (유저 2026-09-13): the canvas zoom buttons and their keys step
  /// 「배율은 설정에 줌 스냅 설정한대로」 — the SAME list the modifier-pinch
  /// snaps to, read as a ladder instead of as magnets.
  ///
  /// ⚠️A value sitting ON an entry steps to the next one, and "on" is
  /// relative: a zoom that was snapped comes back through two unit
  /// conversions, and 100.0000001% is still 100%.
  static double? stepThroughList(
    double value,
    List<double> snaps, {
    required bool up,
  }) {
    final tolerance = value.abs() * 1e-6;
    double? next;
    for (final candidate in snaps) {
      final beyond = up
          ? candidate > value + tolerance
          : candidate < value - tolerance;
      if (beyond &&
          (next == null || (up ? candidate < next : candidate > next))) {
        next = candidate;
      }
    }
    return next;
  }

  /// The next multiple of [step] past [value], [up] or down — the grid
  /// [stepThroughList] would walk if the list were every multiple.
  ///
  /// 🗣️F-391 (유저 2026-10-17): 「회전 스냅은 하나만 존재하도록」 — the
  /// view's rotate buttons and keys step on the rotation snap's grid, as the
  /// zoom buttons step through the zoom snaps (I-19): from 7° with a 15°
  /// snap, clockwise lands on 15°, not on 22°.
  ///
  /// ⚠️As in [stepThroughList], a value ON a line steps to the next one, and
  /// "on" is relative — an angle comes back through the readout's grid.
  static double stepOnTheGrid(
    double value,
    double step, {
    required bool up,
  }) {
    const tolerance = 1e-6;
    final lines = value / step;
    final next = up
        ? (lines + tolerance).floor() + 1
        : (lines - tolerance).ceil() - 1;
    return next * step;
  }

  /// The pen pressure response (PEN-3): [pressure] through
  /// [AppInputSettings.pressureCurve]. The straight line short-circuits, so
  /// the default path costs nothing and hands a reading on as it came.
  static double applyPressureCurve(double pressure) {
    final curve = settings.value.pressureCurve;
    if (curve.isIdentity) {
      return pressure;
    }
    return curve.evaluate(pressure);
  }

  /// How fast the pen is travelling, as the 0..1 input a 速度 curve reads:
  /// canvas px/s over [AppInputSettings.speedReferencePixelsPerSecond],
  /// capped at 1.
  ///
  /// 🚨**NULL MEANS "NO MEASUREMENT", NOT "STANDING STILL"** — the caller
  /// keeps whatever it last measured. Two pointer readings can share a clock
  /// tick, and reporting 0 for that pair would drop a fast stroke to a dead
  /// stop for one dab. Speed is the only input that needs two readings to
  /// exist at all, which is why it is the only one that can fail to answer.
  static double? normalizedSpeed({
    required double canvasPixels,
    required Duration elapsed,
  }) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (seconds <= 0.0 || !canvasPixels.isFinite) {
      return null;
    }
    return (canvasPixels /
            seconds /
            AppInputSettings.speedReferencePixelsPerSecond)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  /// The device set every timeline EDIT pan uses (range select/move,
  /// comma grips, run handles, block moves): touch joins exactly while
  /// the timeline scroll does NOT own it.
  ///
  /// 🚨결정 10 (유저 확정 2026-08-22) — **A FINGER IS A MOUSE WHEN IT
  /// DRAWS.**
  ///
  /// > 「1핑거 드로잉모드일때는 타임라인 터치시 **선택범위나 엣지조작
  /// > 작동하게하고싶은데 안돼있음.** 1핑거 드로잉일땐 **터치를 마우스로
  /// > 인식**하게하면 **다른 패널도 공통적으로** 마우스로 할수있는조작
  /// > 할수있게되서 **통일성면에서도 좋을거같음**」
  ///
  /// [touchDraws] is the user's own global input MODE. They have already
  /// said, in the canvas, that one finger is the drawing hand; outside the
  /// canvas that same statement reads "one finger is the pointer". So the
  /// timeline's scroll ownership yields to it and every edit pan takes the
  /// finger — the whole surface follows from this one set (eight call
  /// sites: range select/move, comma grips, run handles, the cut-end
  /// handle, lane rows, row chrome, the rail's own row drag).
  ///
  /// ⚠️The cost was named by the USER first, not discovered afterwards:
  /// 「그러면 1핑거 드로잉에선 **타임라인 스크롤 불가**해지는거지. 대신
  /// 엣지조작이나 선택범위가 작동하는거고. **그걸 원해서 한 말이야.**
  /// 어차피 2핑거로 스크롤되니까 문제없고」.
  ///
  /// ⛔It does not reach into the CANVAS — [toolPointerDevices] is that
  /// question and already answers it. This is the outside.
  static Set<PointerDeviceKind> get timelineEditPanDevices => {
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
    if (touchDraws) PointerDeviceKind.touch,
  };

  /// Whether a CELL press of [kind] moves the ACTIVE target — **every device
  /// does** (유저 확정 2026-08-14, T10).
  ///
  /// 유저: 「탭다운 하면 **먼저 기존 선택된거 삭제**하게 하면, 바꾸면
  /// 선택삭제고 거기서 이동하면 선택 새로 추가니까 문제없을거같은데」 ·
  /// 「**클릭하고 떼면 뭐든 비우게**」 · 「행이든 뭐든 동일하게」.
  ///
  /// ⛔This was `false` for everything, from ㉟ 2026-08-12: 「둘 다 선택하려면
  /// 탭. 즉 손 떼야 선택됨」. That is REVERSED — a press picks again — and the
  /// reason it can be, without bringing back the bug ㉟ was fixing, is that
  /// the press and the release now carry DIFFERENT jobs, which they could
  /// not before ([InstantTapRegion.onSettledTap] did not exist):
  ///
  /// * the DOWN moves the active target, and clears the selection only when
  ///   the press landed OUTSIDE it — so a move drag that starts inside one
  ///   survives;
  /// * the RELEASE clears, but only when the pointer never travelled — so a
  ///   range drag that began outside a selection is not left dragging the
  ///   old one along, which it would be if the release were the only clear.
  ///
  /// Whether a press of [kind] on a timeline SURFACE — a frame cell or a
  /// rail row alike — moves the active target on the DOWN (T10).
  ///
  /// 유저 확정 2026-08-14: 「탭다운 하면 **먼저 기존 선택된거 삭제**하게
  /// 하면, 바꾸면 선택삭제고 거기서 이동하면 선택 새로 추가니까
  /// 문제없을거같은데」 · 「**클릭하고 떼면 뭐든 비우게**」 · 「행이든 뭐든
  /// 동일하게」. The cost was named and accepted with it: 「범위 드래그를
  /// 시작만 해도 액티브가 옮겨간다」.
  ///
  /// ⛔This was `false` for every device (㉟, 2026-08-12: 「둘 다 선택하려면
  /// 탭. 즉 손 떼야 선택됨」). What makes the reversal safe is that the press
  /// and the release now carry DIFFERENT jobs, which they could not before
  /// [InstantTapRegion.onSettledTap] existed:
  ///
  /// * the DOWN picks, and clears only when the press landed OUTSIDE the
  ///   selection — the session decides that, in `standOnRow`, so no surface
  ///   has to remember to ask;
  /// * the RELEASE clears, and only when the pointer never travelled.
  ///
  /// 🔬The guard is load-bearing rather than a nicety, and that was
  /// measured: with clearing unconditional, turning this on made an SE row
  /// move stop committing — the pick wiped the very rows the move was about
  /// to carry.
  ///
  /// 🚨⚠️**A FINGER IS CARVED OUT, and that is not T10's doing.** T10 says
  /// nothing about touch. The carve-out predates ㉟ and came from its own
  /// user report — UI-R23 feedback #2: 「the first scroll touch kept moving
  /// the playhead」 — because a finger has no hover, so its press is
  /// genuinely ambiguous with the start of a scroll. That is a fact about
  /// the device rather than a preference, and 「행이든 뭐든 동일하게」 is
  /// about SURFACES (rows vs cells), which this now satisfies exactly.
  /// 🚨★★★IT ASKS THE DOOR NOW (유저 2026-08-29): 「**터치 묘화 on이면 터치가
  /// 마우스랑 완전 똑같이 작용하길 원하는데** 지금 그상태로 터치하면
  /// 탭다운으로 인덱스 바껴야하는데 손떼야 바껴」.
  ///
  /// ⛔The carve-out was never about touch AS SUCH. It is about a finger
  /// that is NAVIGATING — that is why UI-R23 #2 read as a bug (「the first
  /// scroll touch kept moving the playhead」). With 터치 묘화 ON the finger
  /// is not navigating, it IS the pointer, so it presses like one. NOT a
  /// blanket flip: in flip mode a scroll touch still never seeks.
  ///
  /// [toolAcceptsPointer] already answers exactly that question and its own
  /// doc says why this had to come here: 「every tool input layer written
  /// afterwards took fingers in flip mode. Ask THIS from every such layer」.
  /// This gate was one of the layers that had not.
  ///
  /// ⚠️Still a NAMED gate rather than an inline device test, and still not
  /// the ⑮ smell: it is an adapter to [InstantTapRegion.pressSeeksFor], and
  /// the name is what keeps the grid, the sheet and the rail from drifting
  /// apart — the timeline wrote this policy twice before it had one.
  static bool timelineCellPressSeeks(PointerDeviceKind kind) =>
      toolAcceptsPointer(kind);
}
