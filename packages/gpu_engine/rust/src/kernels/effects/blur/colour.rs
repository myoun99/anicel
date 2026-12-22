//! A chain's colour matrix where a blur hands it a plane or it hands one
//! to a blur, and its colour changes, its tables, its gradients, its grain,
//! a glow's bright part and what a picture casts wherever they stand
//! (colour.wgsl) — no blur, but kept with them, as it reads and stores a
//! pixel as they do (held.wgsl).

use super::{Dispatch, GROUP, Hands, TileRect, compile, run};
use crate::device::Engine;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::effects::{
    BRIGHT_WGSL, BRIGHT_WORDS, CAST_WORDS, CHANGE_WGSL, CHANGE_WORDS, GRADIENT_WGSL, GRADIENT_WORDS, MATRIX_WGSL,
    MATRIX_WORDS, NOISE_WGSL, NOISE_WORDS, TABLES_WGSL, Tables,
};
use crate::kernels::shared::{LUMA_WGSL, WIDE_WGSL, room, words_buffer};

/// What a pass makes of each pixel's colour.
#[derive(Clone, Copy)]
pub(crate) enum Colour<'a> {
    /// A colour matrix's words (`effects::matrix_words`).
    Matrix(&'a [u32; MATRIX_WORDS]),
    /// A colour change's (`effects::change_words`).
    Change(&'a [u32; CHANGE_WORDS]),
    /// How bright it is past a threshold (`effects::bright_words`).
    Bright(&'a [u32; BRIGHT_WORDS]),
    /// Each channel through a table of its own ([`Tables`]).
    Tables(&'a Tables),
    /// A gradient across it (`effects::gradient_words`).
    Gradient(&'a [u32; GRADIENT_WORDS]),
    /// Grain over it (`effects::noise_words`).
    Noise(&'a [u32; NOISE_WORDS]),
    /// What the picture casts (`effects::cast_words`).
    Cast(&'a [u32; CAST_WORDS]),
}

pub(crate) struct ColourPass {
    matrix: wgpu::ComputePipeline,
    change: wgpu::ComputePipeline,
    bright: wgpu::ComputePipeline,
    tables: wgpu::ComputePipeline,
    gradient: wgpu::ComputePipeline,
    noise: wgpu::ComputePipeline,
    cast: wgpu::ComputePipeline,
}

impl ColourPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let more = [
            MATRIX_WGSL, CHANGE_WGSL, LUMA_WGSL, BRIGHT_WGSL, TABLES_WGSL, WIDE_WGSL, GRADIENT_WGSL, NOISE_WGSL,
        ];
        let entry = |entry| compile(engine, &more, include_str!("colour.wgsl"), entry);
        Self {
            matrix: entry("matrix_run"),
            change: entry("change_run"),
            bright: entry("bright_run"),
            tables: entry("tables_run"),
            gradient: entry("gradient_run"),
            noise: entry("noise_run"),
            cast: entry("cast_run"),
        }
    }

    /// `colour` over what is handed in over `rect` (`hands[0]`), handed on
    /// as `hands[1]` says. Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        colour: Colour<'_>,
    ) -> Option<Lent> {
        let per_tile = TILE / GROUP;
        let mut tables = None;
        let (pipeline, mut words) = match colour {
            Colour::Matrix(words) => (&self.matrix, words.to_vec()),
            Colour::Change(words) => (&self.change, words.to_vec()),
            Colour::Bright(words) => (&self.bright, words.to_vec()),
            Colour::Gradient(words) => (&self.gradient, words.to_vec()),
            Colour::Noise(words) => (&self.noise, words.to_vec()),
            Colour::Cast(words) => (&self.cast, words.to_vec()),
            Colour::Tables(of) => {
                let held = words_buffer(engine, "channel tables", &of.words[..], wgpu::BufferUsages::STORAGE);
                tables = Some(held);
                (&self.tables, of.paper.map(|side| side as u32).to_vec())
            }
        };
        words.resize(MATRIX_WORDS, 0);
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words,
            groups: (rect.columns * per_tile, rect.rows * per_tile),
        };
        let (room, more): (_, Vec<_>) = (room(engine), tables.iter().collect());
        run(engine, pipeline, (tiles, rect, hands), (0, room), &[dispatch], (&more, None))
    }
}
