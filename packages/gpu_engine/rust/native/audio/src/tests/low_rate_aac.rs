//! An AAC whose core runs at 24 kHz or less — what the core of an HE-AAC
//! stream that does not say so would be (`bundled::plain_aac`): read here
//! when its frames carry no SBR, on every platform, Linux's too, and left
//! to the OS when they do (유저 2026-12-12,
//! se-fallback-opens-the-original-path-Q4: 「우리 디코더로 채운다 — 읽는
//! 길 하나」).

use super::{Span, TempFile, adts_of, decode, expect_left_to_the_os, fixture};
use crate::FORMAT_AAC;

/// `tone_he_aac.m4a` with its config saying plain AAC-LC at its core's
/// 24 kHz: an HE-AAC stream that does not say so — Media Foundation's
/// frames, SBR in every one.
fn sbr_unsaid() -> Vec<u8> {
    let mut bytes = std::fs::read(fixture("tone_he_aac.m4a")).expect("the fixture");
    // The decoder config's four bytes: SBR (5) at 24 kHz, two channels,
    // over AAC-LC at 48 kHz.
    let said = [0x05, 0x80, 0x80, 0x80, 0x04, 0x2B, 0x11, 0x88, 0x00];
    let at = bytes.windows(said.len()).position(|bytes| bytes == said).expect("the config that says SBR");
    // AAC-LC (2) at 24 kHz (6), two channels — and nothing after.
    bytes[at + 5..at + 9].copy_from_slice(&[0x13, 0x10, 0x00, 0x00]);
    bytes
}

/// `adts` with every frame's header naming 24 kHz, the core's rate — as a
/// bare stream of an HE-AAC that does not say so names it. `adts_of` names
/// the rate the movie's sound description says, 48 kHz here.
fn at_the_core_rate(mut adts: Vec<u8>) -> Vec<u8> {
    assert_eq!(adts[2] >> 2 & 0xF, 3, "the movie's 48 kHz");
    let mut at = 0;
    while at + 7 <= adts.len() {
        adts[at + 2] = adts[at + 2] & !0x3C | 6 << 2;
        at += usize::from(adts[at + 3] & 3) << 11 | usize::from(adts[at + 4]) << 3 | usize::from(adts[at + 5] >> 5);
    }
    adts
}

#[test]
fn a_low_rate_aac_whose_frames_carry_no_sbr_is_read_here() {
    let movie = fixture("tone_aac_22khz.m4a");
    let sound = decode(&Span::whole(&movie), 0, -1);
    assert_eq!((sound.format, sound.channels, sound.rate), (FORMAT_AAC, 2, 22_050));
    assert!(sound.samples.iter().any(|&s| s.abs() > 0.05), "the tone, not silence");
    let adts = TempFile::new("tone_22khz.aac", &adts_of(&movie));
    let bare = decode(&Span::whole(adts.path()), 0, -1);
    assert_eq!((bare.format, bare.channels, bare.rate), (FORMAT_AAC, 2, 22_050), "as a bare stream");
}

#[test]
fn a_low_rate_aac_whose_first_frame_does_not_decode_is_left_to_the_os() {
    // Nothing says such a stream is plain: its first frame made a program
    // config element, which this decoder refuses — the movie's one chunk
    // starts where its chunk offsets say.
    let mut bytes = std::fs::read(fixture("tone_aac_22khz.m4a")).expect("the fixture");
    let at = bytes.windows(4).position(|bytes| bytes == b"stco").expect("the chunk offsets") + 12;
    let first = u32::from_be_bytes(bytes[at..at + 4].try_into().expect("four bytes")) as usize;
    bytes[first] = 0b101 << 5;
    let movie = TempFile::new("unread_first.m4a", &bytes);
    expect_left_to_the_os("a first frame that does not decode", &Span::whole(movie.path()));
}

#[test]
fn a_low_rate_aac_whose_frames_carry_sbr_is_left_to_the_os() {
    let unsaid = TempFile::new("sbr_unsaid.m4a", &sbr_unsaid());
    let adts = TempFile::new("sbr_unsaid.aac", &at_the_core_rate(adts_of(unsaid.path())));
    for (what, path) in [("a movie", unsaid.path()), ("a bare stream", adts.path())] {
        expect_left_to_the_os(what, &Span::whole(path));
    }
}
