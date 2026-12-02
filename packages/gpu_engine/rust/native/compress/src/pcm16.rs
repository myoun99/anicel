//! A block of 16-bit PCM, predicted before zstd and restored after it — a
//! conform's blocks (the app's `writeMediaBlob`, read back by
//! native/media's span), each block alone so a window still decodes one
//! block.
//!
//! 🗣️keep-every-save-light-and-every-file-small (유저 2026-12-03, Q2:
//! 「저장속도보단 저장크기가 우선이야」). 🔬A real project's conform (164 s
//! of stereo at 48 kHz, 30.4 MiB of PCM) took 27.3 MiB as zstd took it,
//! block by block; laid out other ways before the same zstd, each block
//! alone (저장 2026-12-03, a read-only probe of a copy):
//!
//! | layout before zstd                      | size  |
//! |-----------------------------------------|-------|
//! | the samples as they are (till now)      | 100%  |
//! | low bytes, then high bytes              | 83.5% |
//! | each sample less the one before, planes | 72.0% |
//! | fixed order 2, zigzag, planes           | 69.4% |
//! | fixed order 3, zigzag, planes           | 67.3% |
//! | (L − R, R), order 2, zigzag, planes     | 66.4% |
//! | the best of six, block by block         | 64.1% |
//!
//! — and of the six, (L − R, R) with order 3 was the best for 55 of the 62
//! blocks, so it is the one this does: a sixth of the compressions the
//! best of six would cost an import, for a block or two of difference.
//!
//! ⛔The prediction is LOSSLESS — every sum wraps, so any 16 bits come back
//! as they went in, the conform's header and the peaks behind its PCM
//! among them (they ride in the first and last blocks).
//!
//! The block, `n` bytes: its first `n / 2 * 2` are `n / 2` samples,
//! little-endian; an odd byte at the end stays as it is. Forward:
//!
//! 1. stereo (2 channels): each frame `(L, R)` becomes `(L − R, R)`;
//! 2. each sample less `3a − 3b + c`, its channel's last three (0 before
//!    the block's first);
//! 3. zigzag (`(r << 1) ^ (r >> 15)`), so a small residual of either sign
//!    is a small number;
//! 4. the low bytes of every sample, then the high bytes.

/// The prediction above, as the framed index names it ([`filter_id`]).
const FIXED_ORDER_3: u8 = 1;

/// The most channels a filter id can name.
const MAX_CHANNELS: usize = 15;

/// What the framed index carries for a block of `channels`-channel PCM
/// predicted here — kind and channel count in one byte, never 0 (0 is a
/// block as it is) — or None for a channel count it cannot name.
pub fn filter_id(channels: usize) -> Option<u8> {
    (1..=MAX_CHANNELS).contains(&channels).then(|| FIXED_ORDER_3 << 4 | channels as u8)
}

/// The channel count `filter` names, or None for one this build does not
/// know.
fn channels_of(filter: u8) -> Option<usize> {
    let channels = usize::from(filter & 0x0F);
    (filter >> 4 == FIXED_ORDER_3 && channels > 0).then_some(channels)
}

fn zigzag(residual: i16) -> u16 {
    ((residual << 1) ^ (residual >> 15)) as u16
}

fn unzigzag(z: u16) -> i16 {
    ((z >> 1) as i16) ^ -((z & 1) as i16)
}

/// Sample `i`'s guess from its channel's last three, `sample` answering
/// each — for [`predict`] the samples it reads, for [`restore`] the ones it
/// has already put back.
fn guess(sample: impl Fn(usize) -> i16, i: usize, channels: usize) -> i16 {
    let back = |k: usize| if i >= k * channels { sample(i - k * channels) } else { 0 };
    back(1).wrapping_mul(3).wrapping_sub(back(2).wrapping_mul(3)).wrapping_add(back(3))
}

fn sample_at(bytes: &[u8], i: usize) -> i16 {
    i16::from_le_bytes([bytes[2 * i], bytes[2 * i + 1]])
}

/// `block`, predicted in place for `channels` channels ([module](self)).
pub fn predict(block: &mut [u8], channels: usize) {
    let count = block.len() / 2;
    let mut samples: Vec<i16> = (0..count).map(|i| sample_at(block, i)).collect();
    if channels == 2 {
        for frame in samples.chunks_exact_mut(2) {
            frame[0] = frame[0].wrapping_sub(frame[1]);
        }
    }
    for i in 0..count {
        let residual = samples[i].wrapping_sub(guess(|k| samples[k], i, channels));
        let [low, high] = zigzag(residual).to_le_bytes();
        block[i] = low;
        block[count + i] = high;
    }
}

/// `block`, which [`predict`] made under `filter`, as it was — in place,
/// through `scratch` (at least `block.len()` bytes), holding nothing of its
/// own: the span that calls it decodes a block for each window a reader
/// moves into. False for a filter this build does not know.
pub fn restore(block: &mut [u8], scratch: &mut [u8], filter: u8) -> bool {
    let Some(channels) = channels_of(filter) else {
        return false;
    };
    let count = block.len() / 2;
    if scratch.len() < 2 * count {
        return false;
    }
    scratch[..2 * count].copy_from_slice(&block[..2 * count]);
    for i in 0..count {
        let residual = unzigzag(u16::from_le_bytes([scratch[i], scratch[count + i]]));
        let sample = residual.wrapping_add(guess(|k| sample_at(block, k), i, channels));
        block[2 * i..2 * i + 2].copy_from_slice(&sample.to_le_bytes());
    }
    if channels == 2 {
        for frame in block[..2 * count].chunks_exact_mut(4) {
            let left = sample_at(frame, 0).wrapping_add(sample_at(frame, 1));
            frame[..2].copy_from_slice(&left.to_le_bytes());
        }
    }
    true
}

#[cfg(test)]
mod tests;
