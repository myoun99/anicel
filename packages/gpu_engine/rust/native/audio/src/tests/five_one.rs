//! AAC of more than two channels, read here up to 5.1 (유저
//! se-fallback-opens-the-original-path-Q5, 2026-12-12: 「5.1까지만」) — each
//! channel in its position's place, as Media Foundation hands them: the
//! order of a WAVE's channel mask (front left, front right, centre, LFE,
//! rear left, rear right), the order the mixer takes a sound's channels in.
//!
//! The fixture is Media Foundation's encode (os.rs). Each channel is a tone
//! of 220 Hz times its place in that order — measured of what Media
//! Foundation decodes of it (2026-12-12): 220, 440 and 660 Hz, the LFE's
//! 880 filtered off by the encoder but for a whisper, 1,100 and 1,320 Hz.

use super::{Span, TempFile, adts_of, decode, expect_left_to_the_os, fixture};

/// The LFE's place among the six.
const LFE: usize = 3;

/// Of each channel of `samples`: the k whose tone of 220·k Hz (k of 1 to
/// 6) is the strongest in it, and its loudest sample.
fn tones(samples: &[f32], channels: usize, rate: i32) -> Vec<(usize, f32)> {
    let frames = samples.len() / channels;
    // Past the first packets' rise, well short of the end.
    let (from, to) = (2048, (2048 + 8192).min(frames));
    (0..channels)
        .map(|channel| {
            let at = |frame: usize| f64::from(samples[frame * channels + channel]);
            let strength = |k: usize| {
                let step = std::f64::consts::TAU * 220.0 * k as f64 / f64::from(rate);
                let (mut cos, mut sin) = (0.0, 0.0);
                for frame in from..to {
                    let phase = step * frame as f64;
                    cos += at(frame) * phase.cos();
                    sin += at(frame) * phase.sin();
                }
                cos * cos + sin * sin
            };
            let strongest = (1..=6).max_by(|&a, &b| strength(a).total_cmp(&strength(b))).expect("six tones");
            let loudest = samples.iter().skip(channel).step_by(channels).fold(0f32, |most, s| most.max(s.abs()));
            (strongest, loudest)
        })
        .collect()
}

/// Holds each channel of a 5.1 decode to its place: the tone of its place,
/// and the LFE all but silent.
fn expect_each_channel_in_its_place(what: &str, span: &Span) {
    let sound = decode(span, 0, -1);
    assert_eq!((sound.format, sound.channels, sound.rate), (crate::FORMAT_AAC, 6, 48_000), "{what}");
    for (place, (tone, loudest)) in tones(&sound.samples, 6, sound.rate).into_iter().enumerate() {
        if place == LFE {
            assert!(loudest < 0.1, "{what}: the LFE, all but silent, not {loudest}");
        } else {
            assert_eq!(tone, place + 1, "{what}: channel {place}'s tone");
            assert!(loudest > 0.3, "{what}: channel {place} sounds, not {loudest}");
        }
    }
}

/// `bytes` with the channel configuration its movie says changed to
/// `config` — the one place the fixture's says 6.
fn movie_saying(bytes: &[u8], config: u8) -> Vec<u8> {
    // The decoder's own config: AAC-LC, 48 kHz, the configuration — behind
    // its tag and length.
    let said = [0x05, 0x80, 0x80, 0x80, 0x02, 0x11, 0xB0];
    let at: Vec<usize> = bytes.windows(said.len()).enumerate().filter(|(_, window)| *window == said).map(|(at, _)| at).collect();
    assert_eq!(at.len(), 1, "the config, once");
    let mut changed = bytes.to_vec();
    changed[at[0] + 6] = 0x80 | config << 3;
    changed
}

/// `stream` with each ADTS header's channel configuration changed to
/// `config`.
fn stream_saying(stream: &[u8], config: u8) -> Vec<u8> {
    let mut changed = stream.to_vec();
    let mut at = 0;
    while at + 7 <= changed.len() {
        assert_eq!(&changed[at..at + 2], &[0xFF, 0xF1], "a header");
        assert_eq!((changed[at + 2] & 1) << 2 | changed[at + 3] >> 6, 6, "the stream said 6");
        changed[at + 2] = changed[at + 2] & !1 | config >> 2;
        changed[at + 3] = changed[at + 3] & 0x3F | (config & 3) << 6;
        at += usize::from(changed[at + 3] & 3) << 11 | usize::from(changed[at + 4]) << 3 | usize::from(changed[at + 5] >> 5);
    }
    assert_eq!(at, changed.len(), "frame after frame, to the end");
    changed
}

#[test]
fn a_5_1_aac_is_read_here_each_channel_in_its_place() {
    let movie = fixture("tone_5_1.m4a");
    expect_each_channel_in_its_place("the movie", &Span::whole(&movie));
    let stream = TempFile::new("tone_5_1.aac", &adts_of(&movie));
    expect_each_channel_in_its_place("the bare stream", &Span::whole(stream.path()));
}

#[test]
fn a_7_1_aac_is_left_to_the_os() {
    // The 5.1's frames under a config that says 7.1: no decoder here reads
    // it — the elements carry 7.1's front-of-centre pair between the centre
    // and the front pair, and this decoder places only up to 5.1.
    let bytes = std::fs::read(fixture("tone_5_1.m4a")).expect("the fixture");
    let said_6 = TempFile::new("said_6.m4a", &movie_saying(&bytes, 6));
    expect_each_channel_in_its_place("the movie as it is", &Span::whole(said_6.path()));
    let movie = TempFile::new("said_7.m4a", &movie_saying(&bytes, 7));
    expect_left_to_the_os("the movie", &Span::whole(movie.path()));
    let frames = adts_of(&fixture("tone_5_1.m4a"));
    let as_it_is = TempFile::new("said_6.aac", &stream_saying(&frames, 6));
    expect_each_channel_in_its_place("the bare stream as it is", &Span::whole(as_it_is.path()));
    let stream = TempFile::new("said_7.aac", &stream_saying(&frames, 7));
    expect_left_to_the_os("the bare stream", &Span::whole(stream.path()));
}
