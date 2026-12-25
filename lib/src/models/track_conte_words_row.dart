import 'layer_id.dart';
import 'timeline_row_address.dart';
import 'track_conte_row.dart' show trackConteRowOf;
import 'track_id.dart';
import 'track_minted_row_id.dart';

/// THE TRACK'S WORDS ROW — the conte sheet's CONTENT column as a row of the
/// conte panel, at the foot of the track's rows.
///
/// 🗣️I-219 (유저 2026-12-12): 「콘티패널 최하단 섹션 … 거기에 내용레이어
/// 추가 … 콘티용지패널에서의 내용칸에 해당하는 텍스트를 표시/편집하기
/// 위한 레이어임. 즉 콘티레이어가 존재해야 편집가능해지는 레이어」. Its
/// blocks are the cuts' conte panels and its words are theirs
/// (`storyboardCellWords`): it is a READING of the conte, the sheet's own,
/// and no layer of its own. So it stands on an address minted from its
/// track ([mintedTrackRowId]), as the conte and camera rows do — but unlike
/// them it is no projection row: no verb resolves it to a cut's layer, so a
/// verb of a layer's cells finds nothing here to act on.
const _prefix = 'conte-words:';

LayerId trackConteWordsRowId(TrackId trackId) =>
    mintedTrackRowId(_prefix, trackId);

/// The track whose words row [layerId] names; null for every other id.
TrackId? trackIdOfConteWordsRow(LayerId layerId) =>
    trackOfMintedRowId(_prefix, layerId);

/// The conte row whose blocks lie on [layerId]'s row of the rail: a conte
/// row's own, and on the words row the conte's own seat's — its blocks are
/// the panels its words are written on. Null for every other row.
({TrackId trackId, int seat})? conteRowLyingOn(LayerId layerId) =>
    switch (trackIdOfConteWordsRow(layerId)) {
      final trackId? => (trackId: trackId, seat: 0),
      null => trackConteRowOf(layerId),
    };

/// Whether [row] is a track's words row.
bool isTrackConteWordsRow(TimelineRowAddress? row) =>
    row is LayerRowAddress && trackIdOfConteWordsRow(row.layerId) != null;
