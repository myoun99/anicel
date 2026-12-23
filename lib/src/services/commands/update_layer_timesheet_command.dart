import '../../models/layer.dart';
import 'link_mirrored_layer_field_command.dart';

/// Flips whether a layer prints on the timesheet — mirrored across its link
/// group and its conte's head, like its name. One undo step.
///
/// 🗣️F-743 (유저 2026-12-22): 「겸용컷, 시트 올리기 내리기 버튼도 그냥
/// 동기화. 링크되있도록.」 ↩️Each cut's own till then.
///
/// [cutId] is null when the flip lands from a gap (B5③ 2026-08-17: the
/// storyboard rail flips the TRACK rows' flags).
class UpdateLayerTimesheetCommand extends LinkMirroredLayerFieldCommand<bool> {
  UpdateLayerTimesheetCommand({
    required super.repository,
    required super.cutId,
    required super.layerId,
    required bool onTimesheet,
  }) : super(
         value: onTimesheet,
         fieldName: 'timesheet flag',
         read: (layer) => layer.onTimesheet,
         write: _writeOnTimesheet,
       );

  static Layer _writeOnTimesheet(Layer layer, bool value) =>
      layer.onTimesheet == value ? layer : layer.copyWith(onTimesheet: value);
}
