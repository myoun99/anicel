part of '../editor_workspace.dart';

/// The BRUSH TIPS as the workspace has them asked for — renaming and deleting
/// one, a cut piece registered as one, and the stamp armed on a fresh cut —
/// beside [_WorkspaceBrushPresets], which keeps the brushes.
class _WorkspaceBrushTips {
  _WorkspaceBrushTips(this._state);

  final _EditorWorkspaceState _state;

  int _registeredCutTipSequence = 0;

  /// Rename a library tip. The model has had this since the library
  /// landed; what it never had was anywhere to be called from.
  ///
  /// Through [AppPromptDialog] — the one "type a short string" window —
  /// so trim, Enter-submits and cancel are decided once, not here.
  Future<void> _renameTip(BrushTipEntry tip) async {
    final name = await showDialog<String>(
      context: _state.context,
      builder: (_) => AppPromptDialog(
        windowKey: const ValueKey<String>('rename-tip-dialog'),
        title: AppText.strings.brRenameTip,
        fieldLabel: AppText.strings.commonNameField,
        initialValue: tip.name,
        confirmLabel: AppText.strings.commonRename,
        fieldKey: const ValueKey<String>('rename-tip-name-field'),
      ),
    );
    if (name != null && name.isNotEmpty) {
      _state._tipLibrary.rename(tip.id, name);
    }
  }

  /// Delete a library tip, behind a confirm.
  ///
  /// The confirm is not a general "are you sure" habit — this app's rule is
  /// that explanatory notices are noise — but deleting is destructive and
  /// unlike a stroke it has no undo behind it. Photoshop and Clip Studio
  /// both ask here too.
  ///
  /// The app's yes/no window ([askConfirm]), as a preset's delete asks —
  /// ↩️it was an `AlertDialog` of its own whose sentence never went
  /// through the string tables, so it spoke English in every language.
  Future<void> _deleteTip(BrushTipEntry tip) async {
    final confirmed = await askConfirm(
      _state.context,
      ConfirmQuestion(
        keys: confirmDialogKeys('delete-tip'),
        title: AppText.strings.brDeleteTip,
        titleIcon: Icons.delete_outline,
        message: AppText.strings.brDeleteTipBody(tip.name),
      ),
      accept: ConfirmChoice(AppText.strings.commonDelete),
    );
    if (confirmed ?? false) {
      await _state._tipLibrary.delete(tip.id);
    }
  }

  /// The id the stamp was last armed for, so a POSE change is not mistaken
  /// for a fresh cut (the slot notifies for both).
  String? _armedCutPieceId;

  /// TS8-adjacent (TS2): a finished cut arms the STAMP.
  ///
  /// 유저: *"잘라내고 나면 찍기로 모드전환"* — cutting is how you get
  /// something to stamp, so the tool that stamps it is where the hand is
  /// going next. TVPaint's cutting tool hands over to its custom brush the
  /// same way.
  ///
  /// It hangs off the SLOT rather than the cut gesture on purpose: the slot
  /// is only ever filled by a cut that actually lifted pixels (scraping an
  /// empty area deliberately leaves the held piece alone), so "a stray
  /// scrape switched my tool" cannot happen without an extra guard. The
  /// pose knobs notify through here too, hence [_armedCutPieceId] — ids are
  /// minted per cut and survive `copyWith`.
  ///
  /// Tool changes are view state, not history: this is one write, and undo
  /// never sees it.
  void armStampOnFreshCut() {
    final piece = _state._cutPieceSlot.piece;
    if (piece == null || piece.image.id == _armedCutPieceId) {
      return;
    }
    _armedCutPieceId = piece.image.id;
    final tools = _state._brushTool;
    if (tools.value.tool == CanvasTool.cutStamp) {
      return;
    }
    tools.bringTool(CanvasTool.cutStamp);
  }

  /// Promotes the held piece into the brush tip library.
  ///
  /// Explicit, and it asks for a name — which is the whole reason cutting
  /// does NOT do this by itself. Photoshop and Clip Studio both make
  /// library registration a separate named command, and TVPaint's Tool
  /// History is the counter-example: it accumulates unnamed near-duplicates
  /// automatically and its own users gave up on it as a store. The user's
  /// objection to the first design was exactly that ("잘라낼 때마다 팁
  /// 라이브러리 늘리는 거 딱히 마음에 안 드는데").
  ///
  /// One field, like Photoshop's. Our tip library has no groups to file
  /// into — that is the preset library — so a second field would be asking
  /// about a place that does not exist.
  Future<void> _registerCutPieceAsTip() async {
    final piece = _state._cutPieceSlot.piece;
    if (piece == null) {
      return;
    }
    _registeredCutTipSequence += 1;
    final name = await showDialog<String>(
      context: _state.context,
      builder: (_) => AppPromptDialog(
        windowKey: const ValueKey<String>('register-cut-tip-dialog'),
        title: AppText.strings.tipRegisterTitle,
        fieldLabel: AppText.strings.commonNameField,
        initialValue: 'Cut $_registeredCutTipSequence',
        confirmLabel: AppText.strings.commonRegister,
        fieldKey: const ValueKey<String>('register-cut-tip-name-field'),
        confirmKey: const ValueKey<String>('register-cut-tip-confirm'),
      ),
    );
    if (name == null || name.isEmpty) {
      return;
    }
    final id = nextUserBrushTipId(sequence: _registeredCutTipSequence);
    await _state._tipLibrary.register(
      await cutPieceToTipMask(piece, id: id),
      name: name,
    );
  }
}
