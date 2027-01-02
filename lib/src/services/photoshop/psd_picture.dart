import 'dart:typed_data';

import '../../core/mask_into_alpha.dart';
import '../../core/rgba_premultiply.dart' show zeroFullyClearPixels;
import 'psd_pixels.dart';

/// A box of pixels: a layer's in its document, or a part of a layer in its
/// own.
typedef PsdBox = ({int left, int top, int width, int height});

/// Where a layer's mask begins in the document, and what it is past its own
/// rectangle.
typedef PsdMaskAt = ({int left, int top, int defaultColor});

/// A picture as its document holds it — a layer's, or the merged one: its
/// planes and the mask that is on, packed, and the box it stands [at] in the
/// document.
///
/// 🚨UNPACKED A ROW AT A TIME AS IT IS CUT, AND KEPT BY NOTHING
/// (a-layered-psd-is-unpacked-whole-before-it-is-cut, 2026-12-26): a
/// document has tens of layers the size of its canvas. ↩️Every layer's
/// planes were unpacked as the document was read and held till the last was
/// cut — and the merged picture's, till it was one RGBA.
final class PsdPicture {
  const PsdPicture({
    required this.samples,
    required this.stored,
    required this.at,
    this.mask,
  });

  final PsdSamples samples;

  /// By channel id: a colour from 0 up, [alphaId], [maskId].
  final Map<int, PsdStoredPlane> stored;
  final PsdBox at;

  /// The mask baked into its alpha, its plane [stored] under [maskId].
  final PsdMaskAt? mask;

  static const int alphaId = -1;
  static const int maskId = -2;

  /// This picture with its bytes its own. A plane is a view of its file, and
  /// a view crosses to another isolate with all it is a view of.
  PsdPicture apart() => PsdPicture(
    samples: samples,
    stored: {
      for (final MapEntry(key: id, value: plane) in stored.entries)
        id: (
          compression: plane.compression,
          lengths: Uint8List.fromList(plane.lengths),
          data: Uint8List.fromList(plane.data),
          width: plane.width,
          height: plane.height,
        ),
    },
    at: at,
    mask: mask,
  );

  /// Its [crop] — in its own pixels — a row at a time: each unpacked, its
  /// mask baked in, its clear pixels all zero ([zeroFullyClearPixels]), into
  /// ONE buffer, handed to [row] with its index from 0 — and the next row's
  /// once [row] returns, so [row] takes what it keeps.
  void rows(
    PsdBox crop, {
    required void Function(int y, Uint8List rgba) row,
  }) {
    final colours = [
      for (var i = 0; i < samples.mode.colorPlaneCount; i += 1) _rowsOf(i),
    ];
    final alpha = _rowsOf(alphaId);
    final oneRow = PsdPlanes(
      mode: samples.mode,
      colorPlanes: [
        // A colour the file holds no plane of is none.
        for (final colour in colours) colour?.row ?? Uint8List(at.width),
      ],
      alphaPlane: alpha?.row,
      width: at.width,
      height: 1,
      palette: samples.palette,
    );
    final maskAt = _maskRows();
    final buffer = Uint8List(crop.width * 4);
    for (var y = 0; y < crop.height; y += 1) {
      final own = crop.top + y;
      for (final colour in colours) {
        colour?.read(own);
      }
      alpha?.read(own);
      oneRow.packInto(buffer, from: crop.left, count: crop.width);
      final top = at.top + own;
      if (maskAt?.call(top) case final mask?) {
        applyMaskToAlphaRow(
          buffer,
          left: at.left + crop.left,
          top: top,
          mask: mask,
        );
      }
      if (alpha != null || maskAt != null) {
        // Photoshop keeps a colour under the pixels no alpha shows, and a
        // mask hides the ones it covers: kept, they are weight in a cel's
        // tiles and in the project's file that nobody ever sees.
        zeroFullyClearPixels(buffer);
      }
      row(y, buffer);
    }
  }

  /// All of it, in its own pixels.
  PsdBox get all => (left: 0, top: 0, width: at.width, height: at.height);

  /// Every pixel of it, row after row — unpacked whole, each time it is
  /// asked. ⚠️The import never asks: it cuts [rows].
  Uint8List rgba() {
    final stride = at.width * 4;
    final whole = Uint8List(stride * at.height);
    rows(all, row: (y, rgba) => whole.setAll(y * stride, rgba));
    return whole;
  }

  PsdPlaneRows? _rowsOf(int id) => switch (stored[id]) {
    null => null,
    final plane => psdPlaneRows(plane, samples, colour: id >= 0),
  };

  /// The mask as it lies over a row of the document: that one row of its
  /// plane, or none of it past its rectangle.
  LayerMask Function(int top)? _maskRows() {
    final (mask, plane, rows) = (this.mask, stored[maskId], _rowsOf(maskId));
    if (mask == null || plane == null || rows == null) {
      return null;
    }
    return (top) {
      final own = top - mask.top;
      final over = own >= 0 && own < plane.height;
      if (over) {
        rows.read(own);
      }
      return (
        plane: rows.row,
        left: mask.left,
        top: top,
        width: plane.width,
        height: over ? 1 : 0,
        defaultColor: mask.defaultColor,
      );
    };
  }
}
