import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/session/pixel_clip.dart';

/// 🗣️유저 2027-01-01 (places-that-act-on-one-of-several-picked-Q3 = a): what
/// a pixel copy took goes back one by one, in the order it was taken — and
/// one picture alone goes onto every cel named.
void main() {
  CutPiece piece(String id) => CutPiece(
    image: BrushStampImage(id: id, width: 1, height: 1, rgba: Uint8List(4)),
    originLeft: 0,
    originTop: 0,
  );
  final [p, q, r, s] = [for (final id in 'pqrs'.split('')) piece(id)];

  BrushFrameKey key(String at) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: LayerId(at[0]),
    pictureId: PictureId.first(FrameId(at)),
  );

  /// Rows of cels of pictures, each picture by its name: its row's letter
  /// first.
  List<PixelRowSeats> seats(List<List<String>> rows, [
    List<List<int>>? asked,
  ]) => [
    for (final row in rows)
      (cels) {
        asked?.add(cels);
        return [
          for (final cel in row)
            [for (final picture in cel.split(' ')) key(picture)],
        ];
      },
  ];

  Map<String, String> laid(
    PixelClip clip,
    List<List<String>> rows, {
    Map<String, String> sharing = const {},
    List<List<int>>? asked,
  }) => {
    for (final MapEntry(key: at, value: piece)
        in clip
            .laidOn(
              seats(rows, asked),
              celOf: (at) => switch (sharing[at.pictureId.cel.spelling]) {
                final shared? => key(shared),
                null => at,
              },
            )
            .entries)
      at.pictureId.cel.spelling: piece.image.id,
  };

  test('one alone goes onto every picture named', () {
    final rows = [
      ['a0', 'a1 a1x'],
      ['b0'],
    ];
    final everywhere = {'a0': 'p', 'a1': 'p', 'a1x': 'p', 'b0': 'p'};
    expect(laid(PixelClip.one(p), rows), everywhere);
    // What was copied beside it held nothing: there is no order to keep.
    expect(
      laid(
        PixelClip([
          [
            [null],
            [p],
          ],
          [
            [null],
          ],
        ]),
        rows,
      ),
      everywhere,
    );
  });

  test('a picture two rows share has a seat in each', () {
    final clip = PixelClip([
      [
        [p],
      ],
      [
        [p],
      ],
    ]);
    expect(clip.pieces, {p});
    expect(
      laid(clip, [
        ['a0'],
        ['b0'],
        ['c0'],
      ]),
      {'a0': 'p', 'b0': 'p'},
    );
  });

  test('several go one by one: row by row, cel by cel, picture by picture', () {
    final clip = PixelClip([
      [
        [p],
        [q, r],
      ],
      [
        [s],
        [null],
      ],
    ]);
    expect(
      laid(clip, [
        ['a0', 'a1 a1x', 'a2'],
        ['b0', 'b1'],
        ['c0'],
      ]),
      {'a0': 'p', 'a1': 'q', 'a1x': 'r', 'b0': 's'},
    );
  });

  test('a picture that held nothing keeps its seat', () {
    expect(
      laid(
        PixelClip([
          [
            [p],
            [null],
            [q],
          ],
        ]),
        [
          ['a0', 'a1', 'a2'],
        ],
      ),
      {'a0': 'p', 'a2': 'q'},
    );
  });

  test('one row goes onto every row, and one cel of a row onto every cel of '
      'the row it meets', () {
    expect(
      laid(
        PixelClip([
          [
            [p],
            [q],
          ],
        ]),
        [
          ['a0', 'a1'],
          ['b0', 'b1'],
        ],
      ),
      {'a0': 'p', 'a1': 'q', 'b0': 'p', 'b1': 'q'},
    );
    expect(
      laid(
        PixelClip([
          [
            [p],
          ],
          [
            [q],
          ],
        ]),
        [
          ['a0', 'a1'],
          ['b0', 'b1'],
        ],
      ),
      {'a0': 'p', 'a1': 'p', 'b0': 'q', 'b1': 'q'},
    );
  });

  test('each row is asked for as many cels as the row it takes holds, and in '
      'each as many pictures', () {
    final asked = <List<int>>[];
    laid(
      PixelClip([
        [
          [p],
        ],
        [
          [q],
          [r, null],
          [s],
        ],
      ]),
      [
        ['a0'],
        ['b0'],
      ],
      asked: asked,
    );
    expect(asked, [
      [1],
      [1, 2, 1],
    ]);
  });

  test('a cel two rows share takes the first to meet it, by either name', () {
    expect(
      laid(
        PixelClip([
          [
            [p],
          ],
          [
            [q],
          ],
        ]),
        [
          ['a0'],
          ['b0'],
        ],
        sharing: {'b0': 'a0'},
      ),
      {'a0': 'p', 'b0': 'p'},
    );
  });
}
