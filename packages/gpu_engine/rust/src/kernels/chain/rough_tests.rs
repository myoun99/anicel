//! A picture eaten into from its edges — fx Roughen Edges — on a real GPU, by
//! what rough.wgsl's head says of it, worked out here in reals: how far each
//! pixel lies from an upright edge, and the clouds `clouds_tests` has.

use super::clouds_tests::Clouds;
use super::depth_tests::depths;
use super::moved_tests::ink;
use super::tests::{chained, held, pixels, tiles};
use super::{Against, Op};
use crate::kernels::effects::CLOUDS_WORDS;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::blur::rough::{ROUGH_NAMED, rough_words};
use crate::kernels::effects::tests::rgba;
use crate::testing::assert_pinned;

/// What is eaten stays and the rest goes; a colour lies where it is gone.
const TURNED: u32 = 1;
const COLOURED: u32 = 2;

/// An edge eaten as the app names it, told in plain numbers: pixels, and a
/// colour's bytes.
struct Rough {
    how: u32,
    border: f64,
    over: f64,
    colour: [u32; 3],
    clouds: Clouds,
}


impl Rough {
    /// Twelve pixels deep, over one.
    fn plain(how: u32) -> Self {
        Self { how, border: 12.0, over: 1.0, colour: [250, 40, 10], clouds: Clouds::deep(0) }
    }

    /// How many pixels deep an edge is looked for, and how much one is.
    fn reach(&self) -> u32 {
        (self.border + self.over / 2.0 + 0.5).ceil() as u32
    }

    fn pixel(&self) -> u32 {
        65535 / self.reach()
    }

    fn words(&self) -> [u32; ROUGH_NAMED] {
        let deep = |pixels: f64| (pixels * f64::from(self.pixel())).round() as u32;
        let sky = self.clouds.words();
        let (sky, noises) = sky.split_at(CLOUDS_WORDS);
        let mut words = vec![self.how];
        words.extend(sky);
        words.extend([self.pixel(), deep(self.border), deep(self.over)]);
        words.extend(self.colour.map(|channel| channel * 257));
        words.extend(noises);
        words.try_into().expect("a rough edge's words")
    }

    fn ops(&self) -> Vec<Op<'static>> {
        let mut ops = depths(self.reach(), self.pixel());
        let lays = Lays::Rough(rough_words(self.words()).expect("a rough edge"));
        ops.push(Op::Laid { lays, against: Against::Back(ops.len()) });
        ops
    }
}

/// The picture: drawn to the left of an upright edge at 60 and a quarter, the
/// pixel it goes through a quarter drawn.
fn drawn(x: i32, _: i32) -> u32 {
    let alpha = match x {
        ..60 => 255,
        60 => 64,
        _ => 0,
    };
    rgba(30, 120, 200, alpha)
}

/// `rough` over it, a pixel at a time: as opaque as is left where the clouds
/// have eaten so deep, and never more than it was — or, turned, as much as
/// they have eaten; and where a colour lies in what is gone, that much of it.
fn stand(said: &str, rough: &Rough) {
    let out = held(&chained(tiles(drawn), &rough.ops()).expect("chain"));
    let (mut some, mut none) = (0, 0);
    for ((x, y), out) in pixels().zip(out) {
        // The tiles' own sides are edges too.
        if x > 60 || !(-90..=60).contains(&x) || !(30..226).contains(&y) {
            continue;
        }
        let own = f64::from(drawn(x, y) >> 24) / 255.0;
        let deep = if x == 60 { own - 0.5 } else { f64::from(59 - x) + 64.0 / 255.0 + 0.5 };
        let eaten = rough.border * rough.clouds.grey(x, y);
        let left = (0.5 + (deep - eaten) / rough.over).clamp(0.0, 1.0);
        let kept = own.min(left);
        let stays = if rough.how & TURNED == 0 { kept } else { own - kept };
        let gone = if rough.how & COLOURED == 0 { 0.0 } else { own - stays };
        let alpha = f64::from(out >> 24) / 255.0;
        // Clouds within three thousandths, each as many pixels deep.
        let room = 0.006 + 0.003 * rough.border / rough.over;
        assert!((alpha - stays - gone).abs() < room, "{said} at {x},{y}: {alpha:.3}, not {:.3}", stays + gone);
        for (channel, (was, laid)) in [30.0, 120.0, 200.0].into_iter().zip(rough.colour).enumerate() {
            let got = f64::from(out >> (8 * channel) & 255) * alpha;
            let want = was * stays + f64::from(laid) * gone;
            assert!((got - want).abs() < 255.0 * room + 1.0, "{said} at {x},{y}: {got:.1}, not {want:.1}");
        }
        some += usize::from(x < 60 && stays > 0.9);
        none += usize::from(x < 60 && stays < 0.1);
    }
    assert!(some > 300 && none > 300, "⛔premise: {said} leaves {some} and takes {none}");
}

#[test]
fn an_edge_is_eaten_as_deep_as_the_clouds_say() {
    for (how, said) in [(0, "gone"), (COLOURED, "coloured"), (TURNED, "turned"), (TURNED | COLOURED, "both")] {
        stand(said, &Rough::plain(how));
        stand(&format!("{said}, softly"), &Rough { over: 12.0, ..Rough::plain(how) });
    }
    for kind in [1, 2] {
        stand(&format!("by clouds of {kind}"), &Rough { clouds: Clouds::deep(kind), ..Rough::plain(0) });
    }
}

/// By white clouds all of it, at the edge half a pixel short of a whole one;
/// by black ones none, and what was half drawn as it was.
#[test]
fn all_or_none_of_it_goes_by_clouds_of_one_colour() {
    let made = |bright: f64| {
        let mut rough = Rough::plain(0);
        (rough.clouds.strong, rough.clouds.bright) = (0.0, bright);
        let out = held(&chained(tiles(drawn), &rough.ops()).expect("chain"));
        let at = |x: i32| out[pixels().position(|pixel| pixel == (x, 100)).expect("a pixel")] >> 24;
        [46, 47, 48, 49, 59, 60, 61].map(at)
    };
    assert_eq!(made(-0.5), [255, 255, 255, 255, 255, 64, 0]);
    // The edge lies at 60 and a quarter, and twelve in from there.
    assert_eq!(made(0.5), [255, 255, 64, 0, 0, 0, 0]);
}

#[test]
fn a_rough_edge_past_what_its_sums_hold_is_refused() {
    let whole = Rough::plain(3).words();
    assert!(rough_words(whole).is_some());
    let but = |at: usize, word: u32| {
        let mut words = whole;
        words[at] = word;
        rough_words(words).is_some()
    };
    let deepest = 65535 - whole[10];
    let refused = [(0, 4), (2, 0), (11, deepest + 1), (11, u32::MAX), (12, 0), (12, 65536), (13, 65536), (15, 65536)];
    for (at, word) in refused {
        assert!(!but(at, word), "word {at} of {word}");
    }
    for (at, word) in [(11, deepest), (12, 65535), (13, 65535), (15, 65535)] {
        assert!(but(at, word), "word {at} of {word}");
    }
}

/// 📌: an edge eaten the same on any device, whoever draws it.
#[test]
fn every_device_eats_the_pinned_edges() {
    let one = Rough { colour: [240, 200, 20], ..Rough::plain(COLOURED) };
    let other = Rough { border: 5.0, over: 3.0, clouds: Clouds::deep(2), ..Rough::plain(TURNED) };
    let ops = [one.ops(), other.ops()].concat();
    let out = held(&chained(tiles(|x, y| ink(x / 9, y / 9)), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/rough", &bytes);
}
