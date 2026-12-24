import 'package:flutter/material.dart';

import '../../models/held_blocks.dart' show FrameSpan;
import '../../models/working_panel.dart';
import '../camera/camera_view_toggle_button.dart';
import '../editor_session_manager.dart';
import '../panels/panel_collapsed_scope.dart';
import '../playback/canvas_playback_controller.dart';
import '../playback/playback_transport_controls.dart';
import '../playback/shown_pace_readout.dart' show PaceRun;
import '../storyboard_playhead_mapping.dart'
    show seekStoryboardPlayheadToTrackStart;

/// What a frame panel's transport drives: its playlist, where a play
/// starts, the frames of the track selected — which a play goes round alone
/// — and where 「처음으로」 goes while the transport is not running there.
typedef PanelTransport = ({
  PlaybackScope scope,
  int Function() startFrame,
  FrameSpan? Function() selected,
  VoidCallback skipToStart,
});

/// [panel]'s transport — ONE answer for its bar's buttons and their keys
/// (F-261: a key presses the button on the panel being worked in, the panel
/// the flip already follows).
PanelTransport panelTransportFor(
  WorkingPanel panel,
  EditorSessionManager session,
) => switch (panel) {
  WorkingPanel.timeline => (
    scope: PlaybackScope.activeCut,
    startFrame: () => session.currentFrameIndex,
    selected: () => session.rangeSelections.onTrack()?.span,
    skipToStart: () => session.selectFrameIndex(0),
  ),
  WorkingPanel.storyboard => (
    scope: PlaybackScope.allCuts,
    startFrame: () => session.playheadCursors.trackFrameNow() ?? 0,
    selected: () => session.rangeSelections.onTrack()?.span,
    skipToStart: () => seekStoryboardPlayheadToTrackStart(session),
  ),
};

/// The run whose pace [panel]'s sill writes (I-208): the run its transport
/// plays ([panelTransportFor]).
PaceRun paceRunFor(WorkingPanel panel, EditorSessionManager session) => (
  controller: session.playbackRig.playback,
  scope: panelTransportFor(panel, session).scope,
);

/// A frame panel's transport, down the panel's left edge — or, while the
/// panel is folded to its bar, at the bar's head (`FramePanelFrame`): its
/// playback buttons and the camera view toggle — what [panel]'s transport
/// drives is [panelTransportFor]'s answer.
///
/// ↩️A ⚙ of the project's settings stood beside them too, until they went
/// to the top strip's ⚙ beside the work's (답 playback-quality-home-Q1
/// 「프로젝트 설정으로 같이」).
///
/// ↩️They stood on the region's 문턱 from 2026-08-10 to F-111 (유저
/// 2026-10-08, F-111-Q1 「버튼행 맨 왼쪽에 고정 — 알약 칸 밖」). The sill's
/// right edge does not move — its tabs grow from the left — whereas a
/// transport leading the command bar's scrolling row slid sideways every
/// time the row changed shape: 「존재할 거면 늘 그 자리에」. Outside the
/// pills' scroller — at the bar's head, in its right group from F-463, at
/// the head again from F-491, and down the panel's edge since I-228 — it
/// keeps that.
///
/// ★And the ZOOM and the x-sheet toggle are not part of it: those reach into
/// the panel's own contents, the one in the bar's right group and the other
/// on the panel's sill. What is here means the same thing whichever panel is
/// open.
class FramePanelTransport extends StatelessWidget {
  const FramePanelTransport({
    super.key,
    required this.session,
    required this.panel,
  });

  final EditorSessionManager session;

  /// Whose transport this is: the timeline plays the active cut, the
  /// storyboard the whole track.
  final WorkingPanel panel;

  /// R28 #1: camera view is a VIEW MODE, so every panel with a transport
  /// carries the toggle beside it — both entrances press the one switch,
  /// the project's camera row's eye ([EditorSessionManager.cameraViewMode]).
  String get _cameraViewKeyValue => switch (panel) {
    WorkingPanel.timeline => 'timeline-camera-view-button',
    WorkingPanel.storyboard => 'storyboard-camera-view-button',
  };

  @override
  Widget build(BuildContext context) {
    final transport = panelTransportFor(panel, session);
    return PlaybackTransportControls(
      controller: session.playbackRig.playback,
      scope: transport.scope,
      playbackStartFrame: transport.startFrame,
      playbackSelected: transport.selected,
      onSkipToStart: transport.skipToStart,
      resolveMeterPeaks: () =>
          session.playbackRig.audioDeviceTransport.meterPeaks,
      isVoiceRecording: session.voiceRecording.isVoiceRecording,
      onToggleVoiceRecording: () =>
          toggleVoiceRecordingWithFeedback(context, session),
      voiceRecordClipLit: session.voiceRecording.voiceRecordClipLit,
      resolveStrings: () => session.uiStrings,
      playsWithout: session.playbackRig.audioDeviceTransport.playsWithout,
      along: PanelCollapsedScope.of(context) ? Axis.horizontal : Axis.vertical,
      afterLoop: (box) => CameraViewToggleButton(
        view: session.cameraViewMode,
        keyValue: _cameraViewKeyValue,
        size: box,
      ),
    );
  }
}
