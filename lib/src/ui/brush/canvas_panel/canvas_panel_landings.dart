part of '../brush_canvas_panel.dart';

/// WHAT A LIFTED CEL WILL SHOW WHERE ITS FLOAT LANDS — laid while the hand
/// still carries it, for the float to be drawn by.
///
/// A collaborator carved out of [_CanvasPanelLift] (2026-12-30) when a lift
/// off a sheet took it past six hundred lines. The lift owns the session;
/// this lays what its confirm would, and writes nothing.
class _LandingsShown {
  _LandingsShown(this._lift);

  final _CanvasPanelLift _lift;

  /// What [key]'s cel will SHOW where [stampDab] — on the canvas — lands
  /// ([FloatLandsOn.landingShown]): made for each place a hand carries the
  /// float to, as the text in hand's landing is
  /// (`_CanvasPanelText._landingOf`, F-344-Q3), and let go of once another
  /// takes its place or the session ends.
  ///
  /// 🚨THE NEWEST ASKED, LAID WITH NO WAIT FOR THE GPU, THE LAST ONE LAID
  /// WHOLE STANDING MEANWHILE ([LaidWhole] — the law the float's resample
  /// is laid by). 🔬H108 (a-big-transform-freezes-and-the-canvas-stops-
  /// following, 2026-11-30, S5_BA cut 352 with every eye on): ↩️each was
  /// made here waited, at every resample a box turned showed, and stood in
  /// the line of all the GPU was handed — 56 floats' resamples: the UI
  /// stood 1.2 to 3 s at a time. Only the first is made at once: nothing
  /// is up to stand meanwhile, and a float on a row that keys a colour
  /// away would show unkeyed till it was.
  LandingPreview? shownOn(BrushFrameKey key, BrushDab stampDab) {
    final cel = _lift._session?.celOf(key);
    if (cel == null) {
      return null;
    }
    final landings = cel.landings ??= LaidWhole(
      begin: (stamp) => _laidOnceTold(cel, stamp),
      holds: (landing, stamp) => landing.isOf(stamp),
    );
    if (landings.shown == null) {
      final landed = _landedOn(cel, stampDab);
      landings.stand(
        _CelLanding(stampDab)
          ..shown = landed == null
              ? null
              : _standing(
                  landed.region,
                  celSurfaceWithTextsLaid(landed.surface),
                ),
        stampDab,
      );
    } else {
      landings.ask(stampDab);
    }
    return landings.shown!.shown;
  }

  /// Told whenever a landing laid with no wait for the GPU comes up on any
  /// cel the lift holds ([FloatLandsOn.landingCameUp]).
  final Telling cameUp = Telling();

  /// The landing of [cel] where [stampDab] lands, begun with no wait for
  /// the GPU ([_layOnceTold]).
  _CelLanding _laidOnceTold(_LiftedCel cel, BrushDab stampDab) {
    final landing = _CelLanding(stampDab);
    unawaited(_layOnceTold(cel, landing));
    return landing;
  }

  /// [landing] laid as [shownOn]'s first is — the cel as its confirm
  /// leaves it ([_landedOn]), its texts laid ([celSurfaceWithTextsLaid]) —
  /// each by its door with no wait for the GPU, and put up once whole,
  /// unless the session let it go meanwhile; then the newest asked since is
  /// begun ([LaidWhole]). One given up — refused, or its tiles not put
  /// after all — leaves what is up standing.
  Future<void> _layOnceTold(_LiftedCel cel, _CelLanding landing) async {
    var givenUp = false;
    void unput() => givenUp = true;
    CelTextLanding? shown;
    try {
      final landed = await _landedOnceTold(cel, landing.stamp, unput: unput);
      if (landed != null && !givenUp) {
        shown = _standing(
          landed.region,
          celSurfaceWithTextsLaid(landed.surface, unput: unput),
        );
      }
    } on GpuRefused {
      givenUp = true;
    }
    final landings = cel.landings;
    if (landings == null || !identical(landings.laying, landing)) {
      shown?.letGo();
      return;
    }
    if (givenUp) {
      shown?.letGo();
      if (landings.layingGivenUp()) {
        landings.layTheNewest();
      }
      return;
    }
    landing.shown = shown;
    final was = landings.shown;
    if (landings.laid() == null) {
      shown?.letGo();
    } else {
      was?.shown?.letGo();
      cameUp.tell();
    }
    landings.layTheNewest();
  }

  /// The picture of [shown] — the cel as a confirm leaves it, its texts
  /// laid — over the [region] it lands in: the row's chain, its keys and
  /// its plugins, runs over it on the engine as it runs over the cel.
  ///
  /// ↩️Over the whole cel where the row's chain ran a plugin at its head
  /// (🗣️I-132-Q32 b: it may change the cel anywhere), while that plugin ran
  /// on the CPU, over the cel alone — until it was a step of the chain
  /// (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
  CelTextLanding _standing(DirtyRegion region, BitmapSurface shown) =>
      CelTextLanding.standing(
        region,
        {
          for (final one in tilesCovering(shown, region)) one.coord: one.tile,
        },
        () => bitmapSurfaceRegionPixels(shown, region),
      );

  /// [cel] as it will stand once [stampDab] — on the canvas — lands on it,
  /// and the region of the cel's grid it lands in: what its confirm lands
  /// ([_CanvasPanelLift._landingOf]). Null when the stamp lands past the
  /// pasteboard, or the hole cannot be cut.
  ///
  /// ⛔THE CONFIRM'S OWN LANDING, made on the hole the session already holds
  /// rather than cutting it again at every move of the hand: the erase is
  /// what [_CanvasPanelLift.holedSurfaceFor] is, and a stamp is blended on
  /// what the dabs before it left (`materializeBrushDabSequenceOnBitmapSurface`, which
  /// the commit runs both through).
  ({BitmapSurface surface, DirtyRegion region})? _landedOn(
    _LiftedCel cel,
    BrushDab stampDab,
  ) {
    final asked = _landingAsked(cel, stampDab);
    if (asked == null) {
      return null;
    }
    final (:holed, :stamp, :region) = asked;
    return (
      surface: materializeBrushDabSequenceOnBitmapSurface(
        surface: holed,
        sequence: BrushDabSequence([stamp]),
      ).surface,
      region: region,
    );
  }

  /// [_landedOn] with no wait for the GPU (`materializeStampOnceTold`, the
  /// same stamp laid by the same kernel — its door alone another). [unput]
  /// is called where its tiles were not put after all.
  Future<({BitmapSurface surface, DirtyRegion region})?> _landedOnceTold(
    _LiftedCel cel,
    BrushDab stampDab, {
    required void Function() unput,
  }) async {
    final asked = _landingAsked(cel, stampDab);
    if (asked == null) {
      return null;
    }
    final (:holed, :stamp, :region) = asked;
    final landed = await materializeStampOnceTold(
      surface: holed,
      dab: stamp,
      unput: unput,
    );
    return (surface: landed.surface, region: region);
  }

  /// What [_landedOn] lays: the stamp of [cel]'s landing where [stampDab]
  /// lands, on the hole the session holds, over the region of the cel's
  /// grid it lands in — null where it lands past the pasteboard, or the
  /// hole cannot be cut.
  ({BitmapSurface holed, BrushDab stamp, DirtyRegion region})? _landingAsked(
    _LiftedCel cel,
    BrushDab stampDab,
  ) {
    final holed = _lift.holedSurfaceFor(cel.key);
    if (holed == null) {
      return null;
    }
    final stamp = _lift._landingOf(cel, stampDab).last;
    final region = stamp.stamp
        ?.landingRect(stamp.center)
        .intersection(holed.pasteboard.region);
    if (region == null) {
      return null;
    }
    return (holed: holed, stamp: stamp, region: region);
  }
}

/// The landing of a lifted cel where its float lands at [stamp] — on the
/// canvas —, once whole: the cel as its confirm leaves it, its texts laid,
/// over the region it lands in ([shown]; null where it lands nowhere).
final class _CelLanding {
  _CelLanding(this.stamp);

  final BrushDab stamp;
  CelTextLanding? shown;

  /// Whether this is the landing of a float at [other]: the same pixels at
  /// the same place.
  bool isOf(BrushDab other) => stamp.landsAs(other);
}
