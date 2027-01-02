part of '../brush_canvas_panel.dart';

/// THE BOOK THE PANEL READS (F-201): which page of [BrushCanvasPanel.book]
/// its reader is on, kept true to the view — and a turn of that page,
/// carried out as a move of the view.
///
/// 🚨Here and not in each host, because the answer needs the WINDOW: 「the
/// page you turned to, while it is whole on screen」 is a question about
/// what the window shows, and only the panel knows the window. The conte
/// counted its pages from the stored view alone, and a view held at the
/// paper's end ([BrushCanvasPanel.viewLimit]) is exactly where that count
/// goes wrong — see [pageReadAt].
///
/// A collaborator of `_BrushCanvasPanelState` like the others, reaching the
/// panel through `_state`.
class _CanvasPanelBook {
  _CanvasPanelBook(this._state);

  final _BrushCanvasPanelState _state;

  /// The reader's notifier this panel hears turns on — remembered, as the
  /// view's is, because the prop can hand over another.
  ValueNotifier<int>? _listened;

  /// True while the panel writes the reader's page itself: hearing its own
  /// write back as a turn would snap the view to where it already is.
  bool _following = false;

  /// True while a turn moves the view. The reader is on the page turned to
  /// whatever the view would read: read back, a page this book does not
  /// have was clamped to its last — and the page can be the NEXT
  /// document's (F-382: a viewer opening a file writes that file's page
  /// while the panel still holds the last one).
  bool _turning = false;

  /// What this panel hears the places of, as [_listened] the turns.
  BookPlaceFollowed? _followed;

  /// Hears [BrushCanvasPanel.book]'s reader and what it is followed along —
  /// the ones the widget holds now.
  void bind() => _hear(_state.widget.book);

  void unbind() => _hear(null);

  void _hear(CanvasBook? book) {
    final reading = book?.reading;
    if (!identical(reading, _listened)) {
      _listened?.removeListener(_turned);
      _listened = reading?..addListener(_turned);
    }
    final followed = book?.followed;
    if (!identical(followed, _followed)) {
      _followed?.removeListener(_bringIntoSight);
      _followed = followed?..addListener(_bringIntoSight);
    }
  }

  /// The place the book is followed to ([CanvasBook.followed]), brought into
  /// the window where it is out of it: its top stands at the window's top —
  /// the page law of a playing run ([pageScrollOffset], F-110), the one the
  /// timeline's frames turn by. Across, where a place may be wider than the
  /// window ever is, one partly seen is in sight.
  ///
  /// 🗣️F-779 (유저 2027-01-01): 「콘티용지패널에서 재생하면 지금 화면밖으로
  /// 헤드 나갔는데도 스크롤 안바뀌니까 그런경우 알아서 스크롤 바뀌게한다
  /// 던가」. ↩️A page was all it turned by.
  ///
  /// A view nobody has framed shows the whole page read, and stays so.
  void _bringIntoSight() {
    final book = _state.widget.book;
    final viewport = _state._viewportState;
    final place = _followed?.place;
    if (book == null ||
        place == null ||
        place.page >= book.pages.length ||
        !_state.mounted ||
        viewport._standsFitted) {
      return;
    }
    final page = book.pages.pageRect(place.page);
    final view = viewport._viewport;
    final from = view.canvasToViewport(
      CanvasPoint(
        x: page.left + place.part.left * page.width,
        y: page.top + place.part.top * page.height,
      ),
    );
    final to = view.canvasToViewport(
      CanvasPoint(
        x: page.left + place.part.right * page.width,
        y: page.top + place.part.bottom * page.height,
      ),
    );
    final window = viewport._resolvedVisibleRect();
    final down =
        pageScrollOffset(
          (offset: window.top, viewport: window.height),
          (start: from.y, extent: to.y - from.y, margin: 0),
        ) -
        window.top;
    final across = from.x < window.right && to.x > window.left
        ? 0.0
        : from.x - window.left;
    if (down == 0 && across == 0) {
      return;
    }
    _turning = true;
    viewport.setViewport(view.translated(dx: -across, dy: -down));
    _turning = false;
    _readOn(book, place.page);
  }

  /// The reader is on [page] — the panel's own word, no turn.
  void _readOn(CanvasBook book, int page) {
    _following = true;
    book.reading.value = page;
    _following = false;
  }

  /// Someone else moved the reader's page — a turn: the view goes to it,
  /// the page's top half a gap under the window's top, at the zoom the
  /// view has (F-201, 유저 2026-09-27: 「그거로 다음페이지 스냅」), and is held
  /// at the paper's ends like every other move.
  ///
  /// A view nobody has framed that the owner fits
  /// ([BrushCanvasPanel.unframedFit]) stays unframed: the owner fits the
  /// page read, so the fit follows the turn with nothing stored — the
  /// conte opens fitted to its body and turns fitted.
  void _turned() {
    final book = _state.widget.book;
    final viewport = _state._viewportState;
    if (_following ||
        book == null ||
        book.pages.length == 0 ||
        !_state.mounted ||
        viewport._standsFitted) {
      return;
    }
    final view = viewport._viewport;
    final top = book.pages.pageRect(book.page).top - book.pages.gap / 2;
    final onScreen = view.canvasToViewport(CanvasPoint(x: 0, y: top)).y;
    _turning = true;
    viewport.setViewport(
      view.translated(
        dx: 0,
        dy: viewport._resolvedVisibleRect().top - onScreen,
      ),
    );
    _turning = false;
  }

  /// After the view moved: the reader's page as [pageReadAt] answers for
  /// the span of the book the window shows. A view nobody has framed says
  /// nothing — the host's page is the one it is fitted to — and nor does
  /// one a framing is on its way to replace ([BrushCanvasPanel.autoFrame]):
  /// it is the last document's.
  ///
  /// 🚨F-382, reopened by the 10-23 hands-on (「줌은 그대로인데 쪽은 1 /
  /// 120」): the next document's paper held the last one's view the frame
  /// it arrived, and the page read off it was written over the page the
  /// file was left at — which the framing then turned back to.
  void followView() {
    final book = _state.widget.book;
    final viewport = _state._viewportState;
    if (_turning ||
        _state._pendingAutoFrame != null ||
        book == null ||
        book.pages.length == 0 ||
        viewport.viewportNotifier.value == null) {
      return;
    }
    final view = viewport._viewport;
    final window = viewport._resolvedVisibleRect();
    final first = view.viewportToCanvas(
      ViewportPoint(x: window.left, y: window.top),
    );
    final last = view.viewportToCanvas(
      ViewportPoint(x: window.right, y: window.bottom),
    );
    final next = pageReadAt(
      book.pages,
      current: book.page,
      top: math.min(first.y, last.y),
      bottom: math.max(first.y, last.y),
    );
    _readOn(book, next);
  }

  /// The page Fit frames — the reader's — or null for a canvas without a
  /// book.
  Rect? get fitRect {
    final book = _state.widget.book;
    return book == null || book.pages.length == 0
        ? null
        : book.pages.pageRect(book.page);
  }
}
