import 'windows_system_parameters.dart';

/// Whether Windows says a screen reader is running: the system flag that
/// Narrator, NVDA and JAWS raise while they run (`SPI_GETSCREENREADER`).
/// False wherever it cannot be asked — every platform but Windows.
///
/// Asked of `user32` straight, not through the app's engine: the answer is
/// wanted while the app's binding is still being made, and user32 is there
/// on every Windows the app runs on.
bool windowsScreenReaderRunning() =>
    (windowsSystemParameter(_spiGetScreenReader) ?? 0) != 0;

/// `SPI_GETSCREENREADER` (winuser.h).
const int _spiGetScreenReader = 0x0046;
