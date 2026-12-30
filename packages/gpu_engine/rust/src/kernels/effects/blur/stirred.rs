//! A picture stirred by a noise — fx Turbulent Displace (stirred.wgsl) —:
//! what the app names it by, held to what its kernel's sums do, and what of
//! the picture it reads.

use crate::kernels::effects::{LATTICE_WORDS, PERLIN_CORNERS, PERLIN_WORDS, Tabled, lets_go_holds, perlin_holds};

pub(super) const STIRRED_WGSL: &str = include_str!("stirred.wgsl");

/// The words of one, those of its table — its noises, a lattice each and how
/// much of it goes in —, and those the app names one by.
pub(crate) const STIRRED_WORDS: usize = 15;
pub(crate) const STIRRED_TABLE: usize = (LATTICE_WORDS + 1) * NOISES;
pub(crate) const STIRRED_NAMED: usize = STIRRED_WORDS + STIRRED_TABLE;
const NOISES: usize = 10;

pub(crate) type Stirred = Tabled<STIRRED_WORDS, STIRRED_TABLE>;

/// `named` as `stirred.wgsl` may run it; `None` where its noise is none, it
/// says what none does, its noises are none or more than its table or more
/// goes in of one than all of it, it lets go of a pixel by words that hold
/// nothing, or a pixel is read, as its words say, from 2^20 pixels off, or
/// moved by more than a word of its sums holds.
///
/// ⛔How far one is read from is the app's to say, once (`StirredAbout`).
/// ↩️Worked out here again and held to that till 2026-12-29, by the most a
/// noise comes to rounded up another way: past some 860 pixels the two were
/// two apart, and a stir as large as the fx list lets it be was refused, its
/// frame not drawn (card a-wide-turbulent-displace-is-refused-by-the-engine).
pub(crate) fn stirred_words(named: [u32; STIRRED_NAMED]) -> Option<Stirred> {
    let stirred = Stirred::split(&named)?;
    let words = &stirred.words;
    let [what, noises, sides] = [words[2], words[3], words[6]];
    let table = || stirred.table.chunks_exact(LATTICE_WORDS + 1);
    let shares: u64 = table().map(|noise| u64::from(noise[LATTICE_WORDS])).sum();
    // No noise is as much as five, nor as steep.
    let a_word = |far: u32| (shares * u64::from((far as i32).unsigned_abs())) >> 16 < 1 << 28;
    let whole = perlin_holds(&words[..PERLIN_WORDS], table().map(|noise| &noise[..LATTICE_WORDS]))
        && what < 3
        && (1..=NOISES as u32).contains(&noises)
        && table().all(|noise| noise[LATTICE_WORDS] <= 1 << 16)
        && lets_go_holds(sides, &words[7..13])
        && words[4..6].iter().all(|&far| a_word(far))
        && words[13..].iter().all(|&reach| reach < 1 << 20);
    whole.then_some(stirred)
}

impl Stirred {
    /// What it reads to put `put`: as far round it as a pixel is read from.
    pub(super) fn round(&self, put: [i32; 4]) -> [i32; 4] {
        let [across, down] = [self.words[13] as i32, self.words[14] as i32];
        [put[0] - across, put[1] - down, put[2] + across, put[3] + down]
    }

    /// How many corners it draws at one pixel.
    pub(super) fn corners(&self) -> u32 {
        self.words[3] * PERLIN_CORNERS
    }
}
