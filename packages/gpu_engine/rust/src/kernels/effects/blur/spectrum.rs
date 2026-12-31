//! A camera lens blur by its spectrum (spectrum.wgsl): what the gather puts,
//! to the byte, at a cost no radius changes. ⏳Beside the gather, for a
//! device's clock to say what it takes.

#[cfg(test)]
#[path = "spectrum_tests.rs"]
mod tests;

use super::*;
use crate::kernels::shared::pipeline_unzeroed;

/// spectrum.wgsl's LINE: a block's points a side.
const LINE: u32 = 2048;
/// The prime its numbers are counted by.
const PRIME: u128 = 0xffff_ffff_0000_0001;

fn power(base: u128, mut exponent: u128) -> u128 {
    let (mut base, mut out) = (base, 1u128);
    while exponent > 0 {
        if exponent & 1 == 1 {
            out = out * base % PRIME;
        }
        base = base * base % PRIME;
        exponent >>= 1;
    }
    out
}

/// The powers of a root of one of the order [`LINE`], two words each: the
/// one whose 32nd power is 8, so that a step of 64 is turned by shifts.
fn roots() -> Vec<u32> {
    let any = power(7, (PRIME - 1) / u128::from(LINE));
    let root = (1..LINE).step_by(2).map(|k| power(any, u128::from(k))).find(|&root| power(root, u128::from(LINE / 64)) == 8);
    let root = root.expect("8 is a root of one of the order 64");
    (0..LINE)
        .flat_map(|k| {
            let word = power(root, u128::from(k)) as u64;
            [word as u32, (word >> 32) as u32]
        })
        .collect()
}

/// `light` with its two tables read out of a buffer, and what that holds:
/// one of each invocation's own is filled anew for each.
fn tables_bound(light: &str) -> (String, Vec<u32>) {
    let (mut source, mut words) = (light.to_owned(), Vec::new());
    for name in ["LIGHT_LINEAR", "LIGHT_STORED_FROM"] {
        let declared = source.find(&format!("var<private> {name}")).expect("declared");
        let end = declared + source[declared..].find(");").expect("its end") + 2;
        let table = source[declared..end].to_owned();
        let first = words.len();
        let listed = &table[table.rfind('(').expect("its words") + 1..table.len() - 2];
        words.extend(listed.split(',').filter_map(|word| word.trim().trim_end_matches('u').parse::<u32>().ok()));
        source.replace_range(declared..end, "");
        source = source.replace(&format!("{name}["), &format!("light_tables[{first}u + "));
    }
    source.push_str("\n@group(0) @binding(8) var<storage, read> light_tables: array<u32>;\n");
    (source, words)
}

pub(crate) struct Spectrum {
    table: IrisTable,
    iris_rows: wgpu::ComputePipeline,
    iris_columns: wgpu::ComputePipeline,
    rows: wgpu::ComputePipeline,
    columns: wgpu::ComputePipeline,
    means: wgpu::ComputePipeline,
    stored: wgpu::ComputePipeline,
    roots: wgpu::Buffer,
    tables: Option<wgpu::Buffer>,
}

impl Spectrum {
    /// ⏳`own_tables`: the light's two tables of each invocation's own, as
    /// light.wgsl has them, for a device to say what that costs it.
    pub(crate) fn new(engine: &Engine, own_tables: bool) -> Self {
        let (mut light, tables) = tables_bound(include_str!("light.wgsl"));
        if own_tables {
            light = include_str!("light.wgsl").to_owned();
        }
        let more = [WIDE_WGSL, LUMA_WGSL, PREMULTIPLY_WGSL, light.as_str()];
        let own = concat!(include_str!("lit.wgsl"), include_str!("spectrum.wgsl"));
        let made = |entry| pipeline_unzeroed(engine, &super::super::sources(&more, own), entry, &[]);
        Self {
            table: IrisTable::new(engine),
            iris_rows: made("spectrum_iris_rows"),
            iris_columns: made("spectrum_iris_columns"),
            rows: made("spectrum_rows"),
            columns: made("spectrum_columns"),
            means: made("spectrum_means"),
            stored: made("spectrum_stored"),
            roots: words_buffer(engine, "spectrum roots", &roots(), wgpu::BufferUsages::STORAGE),
            tables: (!own_tables).then(|| words_buffer(engine, "light tables", &tables, wgpu::BufferUsages::STORAGE)),
        }
    }

    fn lit_by<'a>(&'a self, bound: &[(u32, &'a wgpu::Buffer)]) -> Vec<wgpu::BindGroupEntry<'a>> {
        let tables = self.tables.as_ref().map(|tables| (8, tables));
        whole(&bound.iter().copied().chain(tables).collect::<Vec<_>>())
    }

    /// `picture` of `tiles` blurred by `lens` — one circle after another as
    /// [`LensBlur::run`] has them —, each pass a submit of its own.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        picture: [i32; 4],
        lens: &Lens,
    ) -> Option<Lent> {
        let light = summed(rect, picture, lens.light)?;
        let preserves = q(lens.light.preserves, 16, f64::MAX)? as u32;
        let paper = lens.paper.map_or(picture, |paper| paper.rect);
        let edge = lens.paper.map_or(Edge::Nothing, |paper| paper.edge);
        let colours = lens.parted();
        let circles = lens.circles();
        let laid = circles.iter().map(|&radius| self.table.run(engine, (lens.iris, colours), radius, None));
        let laid: Vec<IrisLaid> = laid.collect::<Option<_>>()?;
        let reaches: Vec<i32> = laid.iter().map(|laid| laid.reach as i32 + ON_THE_EDGE).collect();
        let passed = Passed { across: [picture[0], picture[2]], paper, edge, reaches: reaches.clone() };
        let puts = passed.puts([picture[1], picture[3]]);
        let plane = u64::from(LINE) * u64::from(LINE) * 8;
        let (points, iris) = (engine.spares.of(engine, plane), engine.spares.of(engine, plane));
        let lit: Vec<Lent> = puts.iter().map(|&put| engine.spares.of(engine, lit_bytes(put))).collect();
        let out = engine.spares.of(engine, hands[1].bytes(rect));
        let uniform = |words: &[u32]| words_buffer(engine, "spectrum words", words, wgpu::BufferUsages::UNIFORM);
        for (at, (&put, laid)) in puts.iter().zip(&laid).enumerate() {
            let far = reaches[at];
            let (paper, edge) = passed.sheet(&puts, at);
            let (reads, from) = match at {
                0 => (hands[0].held(rect), tiles),
                _ => (lit_over(puts[at - 1]), lit[at - 1].buffer()),
            };
            let held = uniform(&held_words(reads, lit_over(put), rect, [0; 2]));
            let fringe = if at == 0 { q(lens.fringe / MOST_FRINGE, 16, f64::MAX)? as u32 } else { 0 };
            let words = |put: [i32; 4], [x, y]: [i32; 2], circle: u32, channel: u32| {
                let mut own = light.to_vec();
                own.extend([x as u32, y as u32]);
                own.extend(put.iter().chain(&paper).map(|&side| side as u32));
                own.extend([edge.word(), laid.reach, laid.rows, 2 * colours.len() as u32, circle, fringe, channel, preserves]);
                own.extend([0; 2]);
                uniform(&own)
            };
            let takes = LINE as i32 - 2 * far;
            let firsts = |first: i32, end: i32| (first..end).step_by(takes as usize).map(move |at| at - far);
            let lines = (LINE, 1, 1);
            for circle in 0..colours.len() as u32 {
                let own = words(put, [0; 2], circle, 0);
                encode(engine, &[
                    Encoded {
                        pipeline: &self.iris_rows,
                        bound: whole(&[(3, &own), (5, iris.buffer()), (6, &laid.table), (7, &self.roots)]),
                        groups: lines,
                    },
                    Encoded {
                        pipeline: &self.iris_columns,
                        bound: whole(&[(5, iris.buffer()), (7, &self.roots)]),
                        groups: lines,
                    },
                ]);
                // Which circle each channel reads, as gather_circle has it.
                let channels = (0..4u32).filter(|&channel| [0, 1, 2, 1][channel as usize].min(colours.len() as u32 - 1) == circle);
                for channel in channels {
                    for y in firsts(put[1], put[3]) {
                        for x in firsts(put[0], put[2]) {
                            let mut part = put;
                            part[0] = x + far;
                            part[1] = y + far;
                            part[2] = part[2].min(x + LINE as i32 - far);
                            part[3] = part[3].min(y + LINE as i32 - far);
                            let own = words(part, [x, y], circle, channel);
                            encode(engine, &[Encoded {
                                pipeline: &self.rows,
                                bound: self.lit_by(&[(0, &held), (1, from), (3, &own), (4, points.buffer()), (7, &self.roots)]),
                                groups: lines,
                            }]);
                            encode(engine, &[Encoded {
                                pipeline: &self.columns,
                                bound: whole(&[(4, points.buffer()), (5, iris.buffer()), (7, &self.roots)]),
                                groups: lines,
                            }]);
                            encode(engine, &[Encoded {
                                pipeline: &self.means,
                                bound: whole(&[
                                    (0, &held), (2, lit[at].buffer()), (3, &own), (4, points.buffer()),
                                    (6, &laid.table), (7, &self.roots),
                                ]),
                                groups: lines,
                            }]);
                        }
                    }
                }
            }
            if at + 1 == puts.len() {
                let held = uniform(&held_words(lit_over(put), hands[1].held(rect), rect, [0; 2]));
                // Only the paper is drawn.
                let drawn = inside(put, passed.paper);
                let own = words(drawn, [0; 2], 0, 0);
                let laid = [Laid { buffer: out.buffer(), bytes: hands[1].bytes(rect), under: None }];
                let groups = [drawn[2] - drawn[0], drawn[3] - drawn[1]].map(|side| (side as u32).div_ceil(GROUP));
                encode_laid(engine, &laid, &[Encoded {
                    pipeline: &self.stored,
                    bound: self.lit_by(&[(0, &held), (1, lit[at].buffer()), (2, out.buffer()), (3, &own)]),
                    groups: flat(groups.into()),
                }]);
            }
        }
        Some(out)
    }
}
