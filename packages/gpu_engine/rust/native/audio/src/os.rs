//! The OS's own codec stack — the last stage, for what no bundled decoder
//! reads (native-to-rust-Q6, the user's answer 2026-11-06: 「symphonia 먼저,
//! 못 읽는 것만 지금처럼 OS 로」): HE-AAC, said or carried in the frames of a
//! core at 24 kHz or less (`bundled::plain_aac`), AAC past 5.1 (7.1, a
//! layout its PCE gives — 유저 se-fallback-opens-the-original-path-Q5:
//! 「5.1까지만」), and what only the OS reads — Windows' WMA, MPEG frames
//! behind a RIFX. A
//! sound read here can come out a little differently on each device; one a
//! bundled decoder reads cannot.
//!
//! 🚨★**A STAGE AT THE END, AND NOTHING MORE** (the user's note on that
//! answer: 「읽는길은 하나인게 좋은거지? … 하나로 합칠수있게」 — board
//! audio-one-reading-path). Nothing before it knows it is there, so once
//! our own decoders read what it reads, deleting it leaves one way of
//! reading a sound.
//!
//! Media Foundation on Windows ([media_foundation]), the NDK's MediaCodec on
//! Android ([ndk]), AudioToolbox on Apple's ([audio_toolbox]).

#[cfg(target_vendor = "apple")]
mod audio_toolbox;
#[cfg(windows)]
mod media_foundation;
#[cfg(target_os = "android")]
mod ndk;

use crate::container::Container;
use crate::stream::Opened;

/// The container opened by the OS's codec stack, or None when it does not
/// read it — or this platform has no stage.
pub(crate) fn open(container: &Container) -> Option<Opened> {
    #[cfg(windows)]
    {
        media_foundation::open(container)
    }
    #[cfg(target_os = "android")]
    {
        ndk::open(container)
    }
    #[cfg(target_vendor = "apple")]
    {
        audio_toolbox::open(container)
    }
    #[cfg(not(any(windows, target_os = "android", target_vendor = "apple")))]
    {
        let _ = container;
        None
    }
}
