import 'frame_id.dart';

/// Every picture [cel] holds, shown or not: what is copied, moved, cleared,
/// kept and saved with it, and whether it holds any.
Iterable<PictureId> picturesOf(FrameId cel) => [PictureId.first(cel)];

/// What [cel] shows — its pictures as its eyes and its order lay them.
PictureId pictureShownBy(FrameId cel) => PictureId.first(cel);

/// The one picture of [cel] the hand stands on: what a stroke draws into.
PictureId pictureStoodOn(FrameId cel) => PictureId.first(cel);
