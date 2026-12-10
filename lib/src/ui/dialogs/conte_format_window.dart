import 'package:flutter/material.dart';

import '../../models/conte/conte_camera_room.dart';
import '../../models/conte/conte_sheet_form.dart';
import '../../models/conte/conte_words_size.dart';
import '../text/app_strings.dart';
import '../text/imported_fonts.dart' show ImportedFonts;
import '../text/letter_face_list.dart';
import '../text/printed_letter_faces.dart';
import '../widgets/app_window.dart';
import '../widgets/field_slider.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';
import 'dialog_verb.dart';
import 'work_and_cut_setting_field.dart';

/// What the 「콘티 용지 서식」 window answers: the form the sheet is printed
/// in and whether its pictures stand in the black, the front the conte
/// book is printed with — its cover, and the blank page behind it —
/// whether a cell writes what its camera does (I-93), how much of the
/// sheet a cell whose camera moves takes (I-82), the size a cell writes
/// its ACTION and DIALOGUE words at, and the family every word is set in —
/// null for the app's own faces (I-215).
typedef ConteFormat = ({
  ConteSheetForm form,
  bool outlined,
  bool cover,
  bool blankPage,
  bool fixedText,
  ConteCameraRoom cameraRoom,
  double wordsSize,
  String? fontFamily,
});

/// The cuts the window's 컷 설정 rows are about: the [words] that say which,
/// and the room and the fixed text the first of them keeps (null for the
/// format's), as the cut button shows the first addressed cut's.
typedef ConteFormatCuts = ({
  String words,
  ConteCameraRoom? room,
  bool? fixedText,
});

/// What the window's 저장 gives: the work's [format], and the room and the
/// fixed text picked for the cuts it is about ([cutCameraRoom] · [cutFixedText]
/// — null where none was picked, its `to` null for the format's; I-82 · F-542).
typedef ConteFormatSave = ({
  ConteFormat format,
  ({ConteCameraRoom? to})? cutCameraRoom,
  ({bool? to})? cutFixedText,
});

/// The words [room] is picked by — the whole work's two, and the third of
/// the 컷 설정 row for a cut that takes the format's (null).
String conteCameraRoomName(ConteCameraRoom? room) => switch (room) {
  ConteCameraRoom.grows => AppText.strings.conteCameraRoomGrows,
  ConteCameraRoom.inCell => AppText.strings.conteCameraRoomInCell,
  null => AppText.strings.conteCameraRoomAsSheet,
};

/// 「콘티 용지 서식」: the conte sheet's settings, in a window of their own
/// as the timesheet's are (`TimesheetFormatWindow`). Pops the edited
/// [ConteFormat], or null when cancelled.
///
/// 🗣️유저 2026-10-12 (I-93): 「타임시트처럼 전용 설정창 만들어서 거기다 표지
/// 빈용지체크 이런거 다 넣고 … 캔버스 베이스 패널은 무언가 설정할게 있다면
/// 설정버튼만들어서 누르면 창 열려서 거기서 설정하도록」. ↩️The two switches
/// were rows of the panel's settings list from I-59 (10-07) until this
/// window, each a row a key pressed (I-40); a button in a window takes no
/// key (I-40-Q1), so the key is the one that opens the window.
///
/// The form is picked from a list, as the envelope's is (I-93: 「이런 프리셋
/// 변경은 특히 앱 통틀어서 리스트 팝오버로」), and the outline is either
/// form's (유저 2026-10-21, I-118: 「서식 옵션으로 공통적용되게 화면에 검은
/// 외곽선 적용/미적용 버튼」). The camera's room is the whole work's and,
/// under it, the [cuts]' own (I-82-Q1 「서식 전체 + 컷마다 덮어쓰기」).
///
/// 🗣️I-82 (유저 2026-10-31): 「컷별 카메라움직임 설정은 콘티용지서식에
/// 넣자. 카메라 움직임항목에서 전체 설정이랑 컷 설정 두고, 컷 설정에선
/// 현재컷(컷이름) 이런식으로 텍스트 보여주고 해당 항목안에 버튼있는느낌.
/// 기본값은 정해진대로 서식따름.」 ↩️A cut's own stood in 컷 설정.
class ConteFormatWindow extends StatefulWidget {
  const ConteFormatWindow({
    super.key,
    required this.initial,
    required this.cuts,
    this.fonts,
  });

  final ConteFormat initial;

  /// The faces brought and carried, which the font row lists beside the
  /// app's own ([LetterFaceList]); null lists the app's alone.
  final ImportedFonts? fonts;

  /// Null in the gap: no cut to set one for, so the row refuses.
  final ConteFormatCuts? cuts;

  @override
  State<ConteFormatWindow> createState() => _ConteFormatWindowState();
}

class _ConteFormatWindowState extends State<ConteFormatWindow> {
  late ConteSheetForm _form = widget.initial.form;
  late bool _outlined = widget.initial.outlined;
  late bool _cover = widget.initial.cover;
  late bool _blankPage = widget.initial.blankPage;
  late bool _fixedText = widget.initial.fixedText;
  late ConteCameraRoom _cameraRoom = widget.initial.cameraRoom;
  late double _wordsSize = widget.initial.wordsSize;
  late String? _fontFamily = widget.initial.fontFamily;

  /// The room picked for the cuts — null until one is, so a range whose
  /// cuts differ keeps each one's own until then.
  ({ConteCameraRoom? to})? _cutCameraRoom;

  /// The fixed text picked for the cuts, likewise.
  ({bool? to})? _cutFixedText;

  static String _formName(ConteSheetForm form) => switch (form) {
    ConteSheetForm.analog => AppText.strings.conteFormAnalog,
    ConteSheetForm.digital => AppText.strings.conteFormDigital,
  };

  /// One row of the window: [label], and what sets it.
  static Widget _field(String label, Widget child) => AppWindowField(
    label: label,
    child: Align(alignment: Alignment.centerLeft, child: child),
  );

  /// The forms, the one picked lit.
  List<PanelFlyoutEntry> _forms() => ConteSheetForm.values.asFlyoutChoices(
    current: _form,
    keyPrefix: 'conte-format-form-',
    labelOf: _formName,
    onPicked: (form) => setState(() => _form = form),
  );

  /// How much a moving camera's cell takes, the one picked lit — a list, as
  /// the form is (I-93 「리스트 팝오버로」).
  Widget _cameraRoomButton() => PanelFlyoutButton(
    key: const ValueKey<String>('conte-format-camera-room'),
    label: conteCameraRoomName(_cameraRoom),
    entriesBuilder: () => ConteCameraRoom.values.asFlyoutChoices(
      current: _cameraRoom,
      keyPrefix: 'conte-format-camera-room-',
      labelOf: conteCameraRoomName,
      onPicked: (room) => setState(() => _cameraRoom = room),
    ),
  );

  /// How much a moving camera's cell takes: the whole work's and the cuts'.
  Widget _cameraRoomField() => WorkAndCutSettingField<ConteCameraRoom>(
    label: AppText.strings.conteCameraRoom,
    work: _cameraRoomButton(),
    cutWords: widget.cuts?.words,
    keyValue: 'conte-format-cut-camera-room',
    choices: ConteCameraRoom.values,
    picked: _cutCameraRoom,
    stands: widget.cuts?.room,
    nameOf: conteCameraRoomName,
    choiceKeyOf: (room) => room?.name ?? 'format',
    onPicked: (room) => setState(() => _cutCameraRoom = (to: room)),
  );

  /// One page of the front, put in or left out.
  Widget _page(String keyValue, bool on, ValueChanged<bool> onChanged) {
    final strings = AppText.strings;
    return TogglePill(
      keyValue: keyValue,
      on: on,
      words: (on: strings.conteFrontIn, off: strings.conteFrontOut),
      onChanged: onChanged,
    );
  }

  /// Whether each cell writes what its camera does over its ACTION words
  /// (🗣️I-93, 유저 2026-10-12: 「고정텍스트 표기할지 안할지 콘티용지패널에
  /// 설정할수있도록」).
  Widget _fixedTextSwitch() {
    final strings = AppText.strings;
    return TogglePill(
      keyValue: 'conte-format-fixed-text',
      on: _fixedText,
      // ⚠️Mine: the outline's words — a plain on and off in every language.
      words: (on: strings.conteOutlineOn, off: strings.conteOutlineOff),
      onChanged: (on) => setState(() => _fixedText = on),
    );
  }

  /// Whether a cell writes its fixed lines: the whole work's and the cuts',
  /// as the camera's room is (F-542).
  Widget _fixedTextField() => FixedTextSettingField(
    work: _fixedTextSwitch(),
    keyValue: 'conte-format-cut-fixed-text',
    cutWords: widget.cuts?.words,
    picked: _cutFixedText,
    stands: widget.cuts?.fixedText,
    onPicked: (on) => setState(() => _cutFixedText = (to: on)),
  );

  /// The size a cell writes its ACTION and DIALOGUE words at — a half point
  /// a step (🗣️I-215, 유저 2026-12-10: 「내용/대사의 글자 크기 … 변경가능하게」).
  Widget _wordsSizeField() => FieldSlider(
    key: const ValueKey<String>('conte-format-words-size'),
    label: AppText.strings.conteWordsSize,
    value: _wordsSize.clamp(conteWordsSizeMin, conteWordsSizeMax),
    min: conteWordsSizeMin,
    max: conteWordsSizeMax,
    divisions: ((conteWordsSizeMax - conteWordsSizeMin) * 2).round(),
    unit: ' pt',
    onChanged: (size) => setState(() => _wordsSize = size),
  );

  /// The family every word of the paper is set in, from the list the text
  /// tool picks from (🗣️I-215, 유저 2026-12-10: 「폰트는 그냥 모든 텍스트에
  /// 적용되고」 · 「앱이 이미 가진 폰트 고르기 … 그 위젯 그대로」) — each family
  /// the PDF cannot carry saying so on its row (I-215-Q1).
  Widget _fontField(BuildContext context) => _field(
    AppText.strings.conteFont,
    PanelFlyoutButton(
      key: const ValueKey<String>('conte-format-font'),
      label: LetterFaceList.nameOf(_fontFamily),
      entriesBuilder: () => LetterFaceList(
        keyPrefix: 'conte-format',
        fonts: widget.fonts,
        onPicked: (family) => setState(() => _fontFamily = family),
        warningOf: _leftOutOfThePdf,
      ).entries(context, inUse: (value: _fontFamily, mixed: false)),
    ),
  );

  /// The PDF's word on [family]'s row: that it prints in the app's faces,
  /// where the family's files may not ride in one ([leftOutOfPrint]).
  String? _leftOutOfThePdf(String family) =>
      leftOutOfPrint(widget.fonts?.filesSetWith(family) ?? const [])
      ? AppText.strings.contePdfFontLeftOut
      : null;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppWindow(
      windowKey: const ValueKey<String>('conte-format-window'),
      title: strings.conteFormatTitle,
      titleIcon: Icons.description_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 460,
      body: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _field(
              strings.conteForm,
              PanelFlyoutButton(
                key: const ValueKey<String>('conte-format-form'),
                label: _formName(_form),
                entriesBuilder: _forms,
              ),
            ),
            _field(
              strings.conteOutline,
              TogglePill(
                keyValue: 'conte-format-outline',
                on: _outlined,
                words: (on: strings.conteOutlineOn, off: strings.conteOutlineOff),
                onChanged: (on) => setState(() => _outlined = on),
              ),
            ),
            _field(
              strings.conteCoverPage,
              _page(
                'conte-format-cover',
                _cover,
                (on) => setState(() => _cover = on),
              ),
            ),
            _field(
              strings.conteBlankPage,
              _page(
                'conte-format-blank-page',
                _blankPage,
                (on) => setState(() => _blankPage = on),
              ),
            ),
            _fixedTextField(),
            _cameraRoomField(),
            _fontField(context),
            _wordsSizeField(),
          ],
        ),
      ),
      actions: saveActions(context, prefix: 'conte-format', onSave: _save),
    );
  }

  void _save() => Navigator.of(context).pop<ConteFormatSave>((
    format: _edited,
    cutCameraRoom: _cutCameraRoom,
    cutFixedText: _cutFixedText,
  ));

  ConteFormat get _edited => (
    form: _form,
    outlined: _outlined,
    cover: _cover,
    blankPage: _blankPage,
    fixedText: _fixedText,
    cameraRoom: _cameraRoom,
    wordsSize: _wordsSize,
    fontFamily: _fontFamily,
  );
}
