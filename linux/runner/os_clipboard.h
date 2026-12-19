#ifndef RUNNER_OS_CLIPBOARD_H_
#define RUNNER_OS_CLIPBOARD_H_

#include <flutter_linux/flutter_linux.h>

// a-picture-copied-elsewhere-pastes-into-the-canvas (user 2026-12-20): the
// pictures other programs copy, and the ones this one copies for them —
// registers the 'anicel/os_clipboard' method channel
// (lib/src/native/os_clipboard.dart says what is asked of every runner).
// Call once from my_application_activate after the FlView is added to the
// window.
void anicel_os_clipboard_register(FlView* view);

#endif  // RUNNER_OS_CLIPBOARD_H_
