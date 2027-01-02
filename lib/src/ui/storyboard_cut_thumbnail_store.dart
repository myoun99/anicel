import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../core/keyed_notices.dart';
import '../core/once_a_microtask.dart';
import '../core/signed_memo.dart';
import '../models/app_camera_look_settings.dart';
import '../models/brush_frame_cache_invalidation.dart';
import '../models/brush_frame_key.dart';
import '../models/cel_layers.dart';
import '../models/cel_number_letters.dart' show celNumberReadsNow;
import '../models/cel_pictures.dart' show celLayersOf, cutWithLayersHung;
import '../models/conte_group.dart' show contePanelsOf, storyboardLayerForCut;
import '../models/cut.dart';
import '../models/cut_id.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_effect.dart' show EffectKind;
import '../models/layer_id.dart';
import '../models/project_background.dart';
import '../models/storyboard_coverage.dart';
import '../native/qa_memory.dart';
import '../services/cut_frame_composite_plan.dart' show layerColorOfRow;
import '../services/playback/editor_cache_invalidation_hub.dart';
import 'debug/row_picture_steps.dart';
import 'media/shown_rasters.dart';
import 'media/viewer_raster_budget.dart';
import 'media/viewer_render_tier.dart';
import 'playback/picture_failure_report.dart';

/// One picture the storyboard shows: a cut, composited at one of its
/// frames, at one width.
///
/// A cut used to have exactly one, so the cut was the key. It has one per
/// PANEL now — the conte's cells are panels of the cut, and each shows the
/// composite at its own division — so the frame joins the key. A cut with
/// no storyboard row still has a single panel and therefore a single
/// picture, which is the old behaviour arriving as a special case of the
/// new one.
///
/// The WIDTH is the axis that was missing (user, 2026-08-06: the conte's
/// picture cells looked like a quarter of what they should —
/// *"항상 풀퀄리티로 보고싶어"*). One store serves both panels ON PURPOSE — a
/// cell and its strip block are one render, never two that must be kept in
/// step — but they show it at different sizes, so the size joins the key.
/// ↩️It was two fixed tiers (a strip block's 128 and a sheet cell's 640),
/// and a zoomed-in cell or a tall V row stretched the picture past the
/// pixels it had; it is now the size the surface SHOWS it at
/// ([pictureRenderWidthFor] — 유저 2026-09-25 「화면이 필요한 만큼(최대
/// 원본)」, and for the cut blocks 「같은로직으로 법 통일」).
///
/// The REGION is what a conte cell whose camera moves shows instead of the
/// camera's view: the canvas that camera sweeps (`SheetPicture.canvasRegion`
/// — 유저 2026-09-29: 「일단 카메라 팬대로 해당 코마에서 보여주고」). The
/// same frame over another canvas is another picture, so it joins the key;
/// null is the camera's view.
typedef StoryboardThumbnailKey = ({
  CutId cutId,
  int frameIndex,
  ui.Rect? region,
  int width,
});

/// One CEL's picture, at one width: the cel as itself — no look of its
/// row's, on the ground a panel stands on, over its cut's canvas
/// (`PanelPictures.cel`).
///
/// 🗣️I-187 (유저 2026-12-02): a big row shows the cel it stands on at the
/// cursor (Q3 「R2 — R1 + 그 아래 이 행의 지금 프레임 그림 한 장」, Q7 「왼쪽에
/// 한 장」), and its frame blocks each their cel's (Q4 「G2 블록마다 그 셀의
/// 그림」) — one cel, one picture wherever it shows. Held in this store
/// beside the panels', by the same code (I-187 card, 12-02: 「그림을 쥐는
/// 코드는 콘티 것과 같은 코드로 … 바뀌는 것은 열쇠에 (레이어, 셀)이 붙는
/// 것」), under the same budget: a cel's picture is a view of the drawings
/// that re-renders on demand as a panel's is.
///
/// [alone] is the picture of the one layer [cel] names inside the cel, as
/// drawn — the layer panel's row of it.
typedef CelPictureKey = ({BrushFrameKey cel, bool alone, int width});

/// Which of its cut's panels a picture is of: the drawing the panel is of,
/// and which of that drawing's panels it is, counted from the cut's front —
/// what stays the panel's own while an edge moves it to another frame.
typedef _Panel = ({FrameId? drawing, int nth});

/// What a panel's picture was made of ([StoryboardCutThumbnailStore._madeOf]),
/// and the panel it was made for — null for a frame no panel opens at.
@immutable
final class _PanelMade {
  const _PanelMade({required this.of, required this.panel});

  final Object of;
  final _Panel? panel;

  /// The panel is told by what it is made of and the frame it is kept at.
  @override
  bool operator ==(Object other) => other is _PanelMade && other.of == of;

  @override
  int get hashCode => of.hashCode;
}

/// The resolver the storyboard's rows and the conte's page ask while they
/// PAINT — only for what their window shows, saying how many device pixels
/// tall they draw the picture ([shownHeight]), and over which canvas
/// [region] where it is not the camera's view ([StoryboardThumbnailKey]).
/// The width that buys is the store's answer, never the surface's.
typedef StoryboardThumbnailResolver =
    ui.Image? Function(
      Cut cut,
      int frameIndex, {
      required double shownHeight,
      ui.Rect? region,
    });

/// A surface's panel pictures: [resolve] asked while it paints, and
/// [noticesFor] told when a picture of one of the cuts it shows lands or is
/// let go — ONE value, so no surface can draw the pictures without hearing
/// when they change.
///
/// ↩️The storyboard and the conte heard a landing by REBUILDING their
/// whole tab (the store sat in each tab's listenable merge) — at I-22's
/// ten-minute zoom every cut on the film lands one, and each rebuilt the
/// storyboard's ruler, rows and chrome. The folded storyboard row took the
/// resolver alone and heard nothing: its pictures showed whenever
/// something else happened to repaint it. The painters that ask are the
/// ones that repaint now.
///
/// 🚨A PAINTER HEARS ITS OWN CUTS' PICTURES (conte-one-eye-repaints-every-
/// track, 2026-11-08 — the timeline tiles' law, I-22 ③). ↩️Every painter
/// heard [landed]: one conte row's eye re-rendered its track's pictures,
/// and each landing repainted every track's V row — a capture of each.
///
/// [madeOf] says what every picture of a cut is made of, as one value: a
/// surface built again with a cut edited where no picture reads it — a new
/// cut that answers as the old one did — has no picture to ask again
/// (card a-twirl-repaints-the-film-views-cut-band, 11-22).
///
/// [landed] is told of every landing — for what waits on the whole store,
/// never for a painter. [pending] says whether a picture a surface asked
/// for is still to come. ⚠️Ask it once the surfaces have PAINTED: a landing
/// empties what was asked, and the repaint it sets off is what asks again
/// for a picture still behind — heard where the landing is, it answers no
/// for that one.
typedef StoryboardThumbnails = ({
  StoryboardThumbnailResolver resolve,
  Object Function(Cut cut) madeOf,
  Listenable Function(Iterable<CutId> cuts) noticesFor,
  Listenable landed,
  bool Function() pending,
});

/// Renders and caches the composites the storyboard's panels show — and the
/// cels' pictures a big row shows ([celPictureFor], [CelPictureKey]), held
/// beside them by the same code under the one budget.
///
/// [thumbnailFor] is a synchronous paint-time resolver: it returns whatever
/// is cached (possibly stale, possibly null) and puts the panel on the list
/// of what to render, at the width the surface's size asks, when its
/// signature changed. Renders finish → the painters that show the cut
/// repaint with the fresh image ([noticesFor]).
///
/// 🚨★★★ONE RENDER AT A TIME, AND ONLY WHAT IS SHOWN NOW (2026-09-28 —
/// 유저: 「fu파일로, 콘티패널 v행 크기 늘리던 도중에 튕겻어」). Every ask
/// used to start its own render on the spot. A render thaws its cut's cels
/// at the CANVAS's size whatever width it is asked for (2540×1654 in the
/// user's film), and growing the V rows walks up the picture ladder, so
/// each step asked every panel on screen afresh: measured on that film
/// (13 cuts, 26 panels, the whole film on screen), one second of dragging
/// the rows from the floor to 400 had 104 renders running at once, and the
/// first 26 alone took the process from 674MB to 1244MB. That is the
/// crash on a tablet. Now an ask only puts the panel on the list, one
/// render runs, and when it ends the list is emptied: its landing repaints
/// every surface that asked since (they have to, to show it), and they ask
/// again for exactly what they show NOW — a width the hand has already
/// passed or a panel scrolled away is never rendered at all
/// ([ShownRasters.want] — the law of every picture drawn as large as it is
/// shown, since 10-30).
///
/// Invalidation: a structural signature (canvas size, duration, per-layer
/// home/visibility/opacity/frames/EXPOSURES, camera track, layer transforms and
/// the cut fade — everything the camera-view render consumes) plus a
/// per-cut edit generation bumped by the hub's brush-frame events (stroke
/// commit / undo / redo). Camera work, transform-lane edits and exposure
/// moves used to be signature-blind (R4-⑩): a cut whose thumbnail first
/// rendered empty stayed a white block forever unless a stroke landed.
///
/// 🚨THE CUT IS ASKED AS ITS PICTURES SHOW IT ([asPictured]) before either
/// is read — the signature and the render alike — and a picture shows each
/// row's eye from before the solo (`VisibilitySolo.cutAsWithoutSolo`;
/// 🗣️a-solo-redraws-the-conte-panel-pictures-Q1, 유저 2026-12-02 「1번대로」
/// = 「콘티 패널 그림은 솔로를 안 본다」). ↩️The solo's eyes were read as the
/// cut's: engaging it changed the cut's signature, and the store drew its
/// panels again one by one in the solo's look — and again on leaving it.
///
/// The edit generation stays keyed by CUT: a stroke lands somewhere in the
/// cut and the hub says which cut, so every panel of it re-renders. That is
/// correct rather than merely convenient — a drawing may be exposed under
/// several panels at once.
///
/// 🚨★★BOUNDED IN BYTES since 2026-09-11. It used to hold every panel ever
/// looked at — at the conte's 640px, about 0.9MB a 16:9 cell — until the
/// workspace closed, and nothing counted it: no budget, no census row, and
/// a deleted cut's pictures stayed. It now takes ONE VIEWER'S SHARE of the
/// device ([ViewerRasterBudget]): like the viewer's pages, these pictures
/// are a view of the drawings that re-renders on demand, so they answer to
/// the same device law and hear the same memory warning instead of a
/// third number. The least recently asked-for picture goes first — which
/// is also how a deleted cut's pictures leave. They are held as the
/// viewer holds its pages ([ShownRasters] — 유저 10-30 「붙잡는 곳 하나」).
class StoryboardCutThumbnailStore extends ChangeNotifier {
  StoryboardCutThumbnailStore({
    required Future<ui.Image> Function(
      Cut cut,
      int frameIndex,
      int width,
      ui.Rect? region,
    )
    render,
    required ui.Size Function() originalSize,
    Future<ui.Image> Function(
      Cut cut,
      BrushFrameKey cel,
      int frameIndex,
      int width,
    )?
    renderCel,
    Cut Function(Cut cut)? asPictured,
    Object Function(Cut cut, LayerId row)? bankOf,
    ProjectBackground Function()? paper,
    ValueListenable<AppCameraLookSettings>? look,
    EditorCacheInvalidationHub? invalidationHub,
    this.onHeldBytesChanged,
  }) : _render = render,
       _renderCel = renderCel ?? _noCelRender,
       _originalSize = originalSize,
       _asPictured = asPictured ?? _asItIs,
       _bankOf = bankOf ?? _itsOwn,
       _paper = paper ?? _defaultPaper,
       _look = look,
       _hub = invalidationHub {
    _hub?.addBrushFrameListener(_onBrushFrameInvalidated);
    _look?.addListener(_lookChanged);
  }

  /// [cel] of [cut], as [CelPictureKey] says, [width] pixels wide — seen
  /// at [frameIndex], where a movie's picture of it is decoded
  /// (`PanelPictures.cel`).
  final Future<ui.Image> Function(
    Cut cut,
    BrushFrameKey cel,
    int frameIndex,
    int width,
  )
  _renderCel;

  /// A store made with no cel render — a test's of the panels alone —
  /// asked for a cel's picture.
  static Future<ui.Image> _noCelRender(
    Cut cut,
    BrushFrameKey cel,
    int frameIndex,
    int width,
  ) => throw StateError('this store was made with no cel render');

  /// A cut as its pictures show it — the session's: each row's eye from
  /// before the solo (`VisibilitySolo.cutAsWithoutSolo`). The cut as it is
  /// for a store no solo stands over: a test's.
  final Cut Function(Cut cut) _asPictured;

  static Cut _asItIs(Cut cut) => cut;

  /// Whose pictures a row's cels show — the session's: its link group's, or
  /// its own (`RenderCaches.pictureBankOf`). Every picture here is made
  /// of it ([_signatureFor], [_celPicture]): two rows that part keep the ids
  /// of their cels, so one linked again, or parted again by an undo, shows
  /// other pictures under the ids it had — with no stroke drawn for a count
  /// of edits to move. ↩️A cut linked again kept the small picture it had,
  /// on the strip, on the paper and in a big row, till something was drawn
  /// in it (검증/메인PC 2027-01-01). Its own for a store no links stand
  /// behind: a test's.
  final Object Function(Cut cut, LayerId row) _bankOf;

  static Object _itsOwn(Cut cut, LayerId row) => row;

  /// The paper every picture here is drawn on, as the canvas shows it —
  /// the session's: the one a frame's page is laid with
  /// (`ProjectSettings.shownPlanes`). A panel's picture and a cel's are
  /// each made of it ([_madeOf], [celPictureFor]), so a picture drawn on
  /// another paper is drawn again (🗣️I-187-Q12: 「배경이 캔버스용지색대로」).
  /// ↩️Nothing here said which paper a panel had been drawn on: a paper
  /// changed left every panel on the old one. The default paper for a
  /// store no project stands behind: a test's.
  final ProjectBackground Function() _paper;

  static ProjectBackground _defaultPaper() =>
      ProjectBackground.defaultBackground;

  /// The screen's camera look — the session's: how a panel's picture lands
  /// ([AppCameraLookSettings.settings], read by [_render] through
  /// `Camera.shotLanding`; 🗣️F-652-Q3, 유저 2026-12-05: 「따로로 하자」).
  /// A panel's picture is made of it ([_madeOf]), and every painter showing
  /// one is told when it changes ([_lookChanged]), so a panel drawn in the
  /// old look is drawn again. A cel's picture shoots through no camera
  /// (`PanelPictures.cel`) and is not made of it. The look nothing changes
  /// for a store no session stands behind: a test's.
  final ValueListenable<AppCameraLookSettings>? _look;

  void _lookChanged() {
    _shown.noticeAll();
    notifyListeners();
  }

  /// ↩️It could answer null — a panel with nothing to draw, remembered
  /// apart from a picture. A panel's render always answers a picture
  /// (`PanelPictures.render`); only tests ever answered null.
  final Future<ui.Image> Function(
    Cut cut,
    int frameIndex,
    int width,
    ui.Rect? region,
  )
  _render;

  /// The size a picture has at its fullest — the camera frame it renders
  /// through, or the region it shows at a pixel a pixel. No width past it
  /// is ever asked for.
  final ui.Size Function() _originalSize;
  final EditorCacheInvalidationHub? _hub;

  /// What is held, each at the signature it was rendered at — let go past
  /// the budget the least recently asked for first ([ShownRasters.use]),
  /// never the one that just landed. A picture let go takes its signature
  /// with it, so the next [thumbnailFor] renders it again: kept apart, the
  /// signature told the panel it was already rendered, and it stayed an
  /// empty block for good.
  ///
  /// ↩️A picture replaced or let go was disposed after the next frame, for
  /// a `RawImage` of the previous build that might still draw it
  /// (a83c0ad5f); the rows and the cells paint it since d676622b6, asking
  /// on every paint, and a picture already painted holds its own.
  ///
  /// Keyed by a panel's [StoryboardThumbnailKey] or a cel's
  /// [CelPictureKey], each at what it was made of: a panel at its cut's
  /// signature, a cel at its own edits and its canvas — each on its paper.
  late final ShownRasters<Record, Object> _pictures = ShownRasters(
    budget: _budget,
    // Nothing plays the panels, nor the rows' pictures.
    wantedAt: (_) => null,
    lastUsed: (key) => _pictures.usedAt(key),
    rebuild: (change) => change(),
    mounted: () => !_disposed,
    report: (bytes) => onHeldBytesChanged?.call(bytes),
    ended: (over) {
      _shown.notice({for (final key in over) _cutOf(key)});
      notifyListeners();
    },
  );

  /// The cut a picture [key] is of — a panel's, or the cut its cel is in:
  /// the painters that show it listen to that cut ([noticesFor]).
  static CutId _cutOf(Record key) => key is CelPictureKey
      ? key.cel.cutId
      : (key as StoryboardThumbnailKey).cutId;

  /// The cuts shown now, each with the listeners of the painters that show
  /// it ([noticesFor]).
  final KeyedNotices<CutId> _shown = KeyedNotices();
  final Map<CutId, int> _editGenerations = {};

  /// Each cel's edits, as [_editGenerations] counts its cut's: a cel's
  /// picture is drawn again when ITS pixels change, never for a stroke on
  /// another cel of its cut.
  final Map<(LayerId, PictureId), int> _celGenerations = {};
  bool _disposed = false;

  /// Whether a picture a surface asked for is still to come: a render runs
  /// or waits to. What the conte's live pictures wait on before they stand
  /// down (F-215), and what a test waits on, as the timeline's tiles do —
  /// silence for N ms misreads a slow render for a finished one.
  bool get pending => _pictures.pending;

  /// Told whenever [thumbnailBytes] changes, so an owner the memory census
  /// CAN reach is able to report a store that lives in a widget State.
  final void Function(int bytes)? onHeldBytesChanged;

  /// One viewer's share of this device, halved by the memory warning — see
  /// the class doc for why a viewer's.
  final ViewerRasterBudget _budget = ViewerRasterBudget(
    physicalMemoryBytes: QaMemory.physicalMemoryBytes,
  );

  /// What the held pictures cost resident, 4 bytes a pixel.
  int get thumbnailBytes => _pictures.heldBytes;

  /// What may be held now — the pin that the budget is this device's.
  @visibleForTesting
  int get debugByteBudget => _budget.byteBudget;

  /// What a surface takes to draw these pictures: [thumbnailFor], what says
  /// one of its cuts' landed ([noticesFor]), this store as what says any
  /// did, and whether one is still to come.
  late final StoryboardThumbnails thumbnails = (
    resolve: thumbnailFor,
    madeOf: (cut) => _madeOf(_asPictured(cut)),
    noticesFor: noticesFor,
    landed: this,
    pending: () => pending,
  );

  /// What a painter showing [cuts] listens to: a picture of one of them
  /// landed or let go, or one of them drawn on — never another cut's.
  Listenable noticesFor(Iterable<CutId> cuts) =>
      _shown.ofAll(cuts);

  /// The cached picture of [cut] at [frameIndex] for a surface drawing it
  /// [shownHeight] device pixels tall; asks for a (re)render when that
  /// width's signature changed, returning the stale image meanwhile.
  ///
  /// A width that has never landed shows the panel's picture at another
  /// width until it does — 유저 2026-09-25 took exactly that as the cost of
  /// the answer (「확대한 직후 잠깐 이전 해상도가 보였다가 선명해진다」), and
  /// it is never an empty cell for a frame.
  ///
  /// 🚨And a panel MOVED to a frame it has no picture at shows the one it
  /// showed last (card a-panel-behind-a-dragged-edge-shows-no-picture-till-
  /// let-go, 2026-12-28). A picture is kept by its frame, and a panel behind a
  /// dragged edge stands on another at every step — while no picture is made
  /// till the hand is up (`PanelPictures.giveWay`): it stood empty for as long
  /// as the drag.
  ui.Image? thumbnailFor(
    Cut cut,
    int frameIndex, {
    required double shownHeight,
    ui.Rect? region,
  }) {
    final pictured = _asPictured(cut);
    final key = (
      cutId: cut.id,
      frameIndex: frameIndex,
      region: region,
      width: pictureRenderWidthFor(
        shownHeight,
        region?.size ?? _originalSize(),
      ),
    );
    // Asked for: to the young end of the eviction order.
    _pictures.use(key);
    final of = _madeOf(pictured);
    final image = _pictures.imageOf(key);
    final held = _pictures.heldAt(key) as _PanelMade?;
    // ⚡Which panel it is is asked only of a picture to be made again: with a
    // film of 350 cuts on screen every one of them asks at every paint.
    if (held != null && held.of == of) {
      return image;
    }
    final panel = _panelsOf(pictured)[frameIndex];
    _pictures.want(
      key,
      _PanelMade(of: of, panel: panel),
      () => _rendered(pictured, key),
    );
    return held != null && held.panel == panel
        ? image
        : _standInFor(key, panel);
  }

  /// What shows for [key], a picture of [panel], till it lands: the panel's
  /// own at that frame at another width; then the one the panel showed last,
  /// as wide if there is one; then whatever that frame has — a panel given another drawing where it
  /// stands. ⛔In that order: the frame a dragged panel comes to may hold the
  /// picture of the panel that stood there.
  ui.Image? _standInFor(StoryboardThumbnailKey key, _Panel? panel) =>
      _pictures.bestOf((other, at, width, usedAt) {
        if (other is! StoryboardThumbnailKey || other.cutId != key.cutId) {
          return null;
        }
        final itsFrame =
            other.frameIndex == key.frameIndex && other.region == key.region;
        final itsOwn = (at as _PanelMade).panel == panel;
        if (itsOwn && itsFrame) {
          return (3, width);
        }
        // The camera's view and a canvas it sweeps are two pictures; a swept
        // canvas moves with its panel, and is one picture still.
        final itsKind = (other.region == null) == (key.region == null);
        if (panel != null && itsOwn && itsKind) {
          return (other.width == key.width ? 2 : 1, usedAt);
        }
        return itsFrame ? (0, width) : null;
      });

  /// Each panel of [cut] by the frame its picture is of
  /// ([storyboardCellPictureFrame]) — read once a cut, which never changes.
  static Map<int, _Panel> _panelsOf(Cut cut) {
    final kept = _panels[cut];
    if (kept != null) {
      return kept;
    }
    final conteStart = storyboardConteStart(
      storyboardLayerForCut(cut)?.timeline,
    );
    final seen = <FrameId?, int>{};
    return _panels[cut] = {
      for (final cell in contePanelsOf(cut))
        storyboardCellPictureFrame(cell, conteStart: conteStart): (
          drawing: cell.frameId,
          nth: seen.update(cell.frameId, (nth) => nth + 1, ifAbsent: () => 0),
        ),
    };
  }

  static final Expando<Map<int, _Panel>> _panels = Expando('panels by frame');

  /// The cached picture of [cel] of [cut] for a surface drawing it
  /// [shownHeight] device pixels tall, seen at [frameIndex] — as
  /// [thumbnailFor] answers a panel's: asked for again when the cel was
  /// drawn on, or its canvas, its paper or the colour its row shows in
  /// ([layerColorOfRow]) changed, the stale picture meanwhile, and another
  /// width of it until this one lands.
  ui.Image? celPictureFor(
    Cut cut,
    BrushFrameKey cel,
    int frameIndex, {
    required double shownHeight,
  }) => _celPicture(
    cut,
    (cel: cel, alone: false, width: _widthShown(cut, shownHeight)),
    frameIndex,
  );

  /// The picture of the one layer [picture] names inside its cel, as
  /// [celPictureFor] answers the cel's.
  ui.Image? layerPictureFor(
    Cut cut,
    BrushFrameKey picture,
    int frameIndex, {
    required double shownHeight,
  }) => _celPicture(
    cut,
    (cel: picture, alone: true, width: _widthShown(cut, shownHeight)),
    frameIndex,
  );

  static int _widthShown(Cut cut, double shownHeight) => pictureRenderWidthFor(
    shownHeight,
    ui.Size(
      cut.canvasSize.width.toDouble(),
      cut.canvasSize.height.toDouble(),
    ),
  );

  ui.Image? _celPicture(Cut cut, CelPictureKey key, int frameIndex) {
    final (:cel, :alone, width: _) = key;
    final held = cel.pictureId.cel;
    final layers = alone
        ? CelLayers(nodes: [CelLayer(number: cel.pictureId.number)])
        : celLayersOf(cut, cel.layerId, held);
    final madeOf = (
      _bankOf(cut, cel.layerId),
      _laidDigest(layers),
      [
        for (final layer in layers.layers)
          _celGenerations[cel.atLayer(layer.number).cel] ?? 0,
      ].join(' '),
      cut.canvasSize.width,
      cut.canvasSize.height,
      _paper(),
      layerColorOfRow(cut, cel.layerId),
    );
    _pictures
      ..want(
        key,
        madeOf,
        () => _renderedCel(
          alone ? cutWithLayersHung(cut, cel.layerId, {held: layers}) : cut,
          key,
          frameIndex,
        ),
      )
      ..use(key);
    return _pictures.imageOf(key) ??
        _pictures.sharpestOf(
          (held) =>
              held is CelPictureKey && held.cel == cel && held.alone == alone,
        );
  }

  /// [key]'s picture of a cel of [cut] — a failure remembered and surfaced
  /// as a panel's is ([_rendered]), its making counted where the debug
  /// window is up ([RowPictureSteps]).
  Future<ui.Image> _renderedCel(Cut cut, CelPictureKey key, int frameIndex) {
    final askedAt = RowPictureSteps.nowMicros;
    return Future.sync(() => _renderCel(cut, key.cel, frameIndex, key.width))
        .then((image) {
          RowPictureSteps.landed(askedAt);
          return image;
        })
        .onError<Object>((error, stack) {
          reportPictureFailure(
            (error, stack),
            library: 'storyboard thumbnails',
            doing:
                'rendering the picture of cel ${key.cel.pictureId.value} of '
                'row ${key.cel.layerId.value} in cut ${cut.id.value}',
            of: (cut: cut, frameIndex: frameIndex),
          );
          Error.throwWithStackTrace(error, stack);
        });
  }

  /// [key]'s picture of [cut]. A failure is remembered at the signature it
  /// was asked at: silently swallowing AND forgetting re-kicked the same
  /// failing render on every rebuild (a hot loop behind a permanently empty
  /// block). The next CONTENT change retries; the failure itself is
  /// surfaced.
  Future<ui.Image> _rendered(Cut cut, StoryboardThumbnailKey key) =>
      Future.sync(
        () => _render(cut, key.frameIndex, key.width, key.region),
      ).onError<Object>((error, stack) {
        reportPictureFailure(
          (error, stack),
          library: 'storyboard thumbnails',
          doing:
              'rendering the storyboard thumbnail for cut '
              '${cut.id.value} at frame ${key.frameIndex}',
          of: (cut: cut, frameIndex: key.frameIndex),
        );
        Error.throwWithStackTrace(error, stack);
      });

  /// The OS says memory is tight: halve, never below one viewer page, and
  /// give back what no longer fits. Idempotent — see [ViewerRasterBudget].
  void respondToMemoryPressure() {
    final before = _pictures.heldBytes;
    _pictures.heardMemoryPressure();
    if (_pictures.heldBytes != before) {
      // Panels still showing an evicted picture ask again — for another
      // width of it, or to render it again.
      _shown.noticeAll();
      notifyListeners();
    }
  }

  /// The cuts drawn on since the last notify, which coalesces them: a
  /// stroke commits MANY hub events, one microtask notify covers them all.
  final Set<CutId> _drawnOn = {};

  void _onBrushFrameInvalidated(BrushFrameCacheInvalidation invalidation) {
    final cutId = invalidation.frameKey.cutId;
    _editGenerations[cutId] = (_editGenerations[cutId] ?? 0) + 1;
    final cel = invalidation.frameKey.cel;
    _celGenerations[cel] = (_celGenerations[cel] ?? 0) + 1;
    // Rendering stays lazy (the next thumbnailFor call sees the bumped
    // signature) but the notify must fire HERE: brush strokes never notify
    // the session, so without it nothing rebuilt a visible storyboard and
    // freshly drawn artwork never reached its thumbnail (the R5-⑩
    // "thumbnails never show up" device report). It repaints the painters
    // that show the cut, which is what asks again.
    if (_disposed) {
      return;
    }
    _drawnOn.add(cutId);
    _drawnOnTold.ask();
  }

  late final _drawnOnTold = OnceAMicrotask(() {
    final drawnOn = {..._drawnOn};
    _drawnOn.clear();
    if (!_disposed) {
      _shown.notice(drawnOn);
      notifyListeners();
    }
  });

  /// [_signatureFor]'s answer per cut INSTANCE, with the edit generation it
  /// was spelled at. A cut is immutable — an edit is a new instance — so an
  /// instance's signature moves only with the generation, which carries the
  /// pixel edits no model does: a stroke leaves the cut as it was. ⚡I-22:
  /// at the ten-minute floor every panel of the film is asked for on every
  /// paint, and each ask spelled the cut's whole layer stack again and
  /// folded every timeline.
  final SignedMemo<int, String> _signatures = SignedMemo('cut signatures');

  /// How many signatures were spelled — the cost [_signatures] keeps off
  /// every paint.
  @visibleForTesting
  int get debugSignaturesSpelled => _spelled;
  int _spelled = 0;

  /// What every panel's picture of [pictured] is made of: the cut
  /// ([_signatureFor]) on the paper it is drawn on ([_paper]), landing as
  /// the screen's look says ([_look]), its numbers in the notation picked
  /// now.
  Object _madeOf(Cut pictured) => (
    _signatureFor(pictured),
    _paper(),
    _look?.value.landing,
    celNumberReadsNow(),
  );

  String _signatureFor(Cut cut) {
    final generation = _editGenerations[cut.id] ?? 0;
    return _signatures.resolve(
      cut,
      generation,
      () {
        _spelled += 1;
        return _spelledSignature(cut, generation, _bankOf);
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _hub?.removeBrushFrameListener(_onBrushFrameInvalidated);
    _look?.removeListener(_lookChanged);
    // Tells the census nothing is held.
    _pictures.clear();
    _shown.clear();
    super.dispose();
  }
}

/// What every panel's picture of [cut] is made of — alike for all of
/// them: a panel's frame is its KEY. ↩️The frame was spelled in here too
/// (since the key took it, 3e46410fa), which made the same cut a string
/// per panel.
String _spelledSignature(
  Cut cut,
  int generation,
  Object Function(Cut cut, LayerId row) bankOf,
) {
  final buffer = StringBuffer()
    ..write(cut.canvasSize.width)
    ..write('x')
    ..write(cut.canvasSize.height)
    ..write('#')
    ..write(generation)
    ..write('#')
    ..write(cut.duration)
    // The thumbnail renders THROUGH the camera: camera work must
    // re-render it (was signature-blind — R4-⑩). The fade component is
    // gone with the cut transform (R4): the effects are TRACK data and
    // never bake into the thumbnail's composite.
    ..write('#cam')
    ..write(cut.camera.track.hashCode);
  final numbered = cut.layers.any(
    (row) => row.effects.any((fx) => fx.kind == EffectKind.celNumber),
  );
  for (final layer in cut.layers) {
    _spellRow(
      buffer,
      layer,
      bank: bankOf(cut, layer.id),
      numbered: numbered,
    );
  }
  return buffer.toString();
}

/// What [layer] is of its cut's picture ([_spelledSignature]), written on
/// [into] — whose its pictures are ([bank]), and what its numbers say too,
/// where the cut writes any ([numbered]).
void _spellRow(
  StringBuffer into,
  Layer layer, {
  required Object bank,
  required bool numbered,
}) {
  into
    ..write('|')
    ..write(layer.id.value)
    ..write(':')
    ..write(bank)
    ..write(':')
    ..write(layer.isVisible)
    ..write(':')
    ..write(layer.opacity)
    ..write(':')
    ..write(layer.frames.length)
    ..write(':')
    ..write(layer.frames.isEmpty ? '' : layer.frames.first.id.value)
    // Layer transforms apply at composite time — lane edits must
    // re-render (was signature-blind — R4-⑩).
    ..write(':')
    ..write(layer.transformTrack.hashCode)
    // Same rule for the blend, the R6 effect chain, the colour a row
    // shows in, its clip and the folder it stands in: each changes the
    // composited pixels and nothing else in this signature would move.
    // ↩️The clip and the folder were not told: a row clipped, or put in
    // a hidden folder, left its cut's panels as they stood.
    ..write(':')
    ..write(layer.blendMode.name)
    ..write(':')
    ..write(Object.hashAll(layer.effects))
    ..write(':')
    ..write(layer.layerColor.hashCode)
    ..write(':')
    ..write(layer.clipsToBelow)
    ..write(':')
    ..write(layer.folderId?.value ?? '')
    // Which frame is EXPOSED at the thumbnail index is timeline data;
    // exposure-only edits used to leave a stale thumb (documented gap,
    // now closed). Deterministic fold over the entries — Map itself
    // hashes by identity.
    ..write(':')
    ..write(_timelineDigest(layer))
    // And what stands inside its cels, by the law of a cel's own picture
    // ([_laidDigest]).
    ..write(':')
    ..write(_celsDigest(layer))
    ..write(':')
    ..write(numbered ? _numbersDigest(layer) : 0);
}

/// What a cel number writes over [layer]'s cels (`celNumberWriting`): the
/// row's name, each cel's and the mark round it, and which of its bank the
/// rows linked with it show — asked only in a cut where one is written.
/// ↩️None was told: a cel given another name left its cut's panels wearing
/// the one it had (F-781).
int _numbersDigest(Layer layer) => Object.hash(
  layer.name,
  Object.hashAll([
    for (final cel in layer.frames) (cel.celNumber, cel.headMark),
  ]),
  Object.hashAllUnordered(layer.celsShownBeside),
);

/// What the cels of [layer] show of the layers inside them — 0 where each
/// holds the one it was born with.
int _celsDigest(Layer layer) {
  var digest = 0;
  for (final cel in layer.frames) {
    if (!cel.layers.isPlain) {
      digest = Object.hash(digest, cel.id, _laidDigest(cel.layers));
    }
  }
  return digest;
}

/// What a picture of a cel of [layers] is made of besides their own: which
/// they are, the lowest first, and how each and each folder is laid.
///
/// ⛔Not a name, nor whether a folder is shut in the panel: no picture is
/// another for one.
int _laidDigest(CelLayers layers) {
  int of(CelLayerNode node) => switch (node) {
    CelLayer(:final number, :final laying) => Object.hash(number, laying),
    CelFolder(:final nodes, :final laying) => Object.hash(
      Object.hashAll(nodes.map(of)),
      laying,
    ),
  };
  return Object.hash(Object.hashAll(layers.nodes.map(of)), layers.laying);
}

int _timelineDigest(Layer layer) {
  var digest = 0;
  for (final entry in layer.timeline.entries) {
    digest = Object.hash(digest, entry.key, entry.value);
  }
  return digest;
}
