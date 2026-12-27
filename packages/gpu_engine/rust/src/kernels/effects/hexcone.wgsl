// HLS, the double hexcone (Joblove and Greenberg, "Color spaces for computer
// graphics", 1978) — a grey's hue red's —, and how a share of a number is
// taken: what the laws of a colour need before them.
//
// ↩️Till 2026-12-26 it said 「as After Effects' colour effects work in it — a
// grey's hue red's」 (card effects-made-our-own-way).
//
// In integers, so every device gives the same number: a channel is 65535 at
// one, a hue 2^16 a sextant, a lightness the highest channel and the lowest
// together (131070 at white), a chroma the one less the other, a share 2^16
// at one. Every product and quotient fits a word, as each function's head
// has it. The app runs the same steps over the one pixel the eyedropper
// reads (`core/double_hexcone.dart`).

const HLS_ONE: u32 = 0x10000u;
const HLS_TURN: u32 = 0x60000u;
const HLS_WHITE: u32 = 131070u;

struct Hls {
  hue: u32,
  light: u32,
  chroma: u32,
}

// The most a colour's channels lie apart at `light`.
fn hls_most(light: u32) -> u32 {
  return min(light, HLS_WHITE - light);
}

// x of whole, x at most it and whole not 0, in 2^16ths, a half up: both
// taken down till whole is below 2^16, so x·2^16 and half of whole more is
// below 2^32.
fn hls_share(x: u32, whole: u32) -> u32 {
  let down = max(firstLeadingBit(whole), 15u) - 15u;
  let all = whole >> down;
  return (((x >> down) << 16u) + (all >> 1u)) / all;
}

// As much of x as `share` of 2^16 is, a half up — x below 2^19, its high
// bits and its low byte apart.
fn hls_part(x: u32, share: u32) -> u32 {
  return ((x >> 8u) * share + (((x & 0xffu) * share) >> 8u) + 0x80u) >> 8u;
}

// value moved `share` of the way `by` says, to either side alike.
fn hls_moved(value: u32, by: i32, share: u32) -> i32 {
  let way = i32(hls_part(u32(abs(by)), share));
  return i32(value) + select(way, -way, by < 0);
}

// Colour c moved `share` of the way to `made`, a channel at a time.
fn hls_toward(c: vec3<u32>, made: vec3<u32>, share: u32) -> vec3<u32> {
  let by = vec3<i32>(made) - vec3<i32>(c);
  return vec3<u32>(
    u32(hls_moved(c.x, by.x, share)),
    u32(hls_moved(c.y, by.y, share)),
    u32(hls_moved(c.z, by.z, share)),
  );
}

// The hue `sextant` on, toward the next where its channel is over the one
// before it, back where under.
fn hls_past(sextant: u32, next: u32, before: u32, chroma: u32) -> u32 {
  let at = sextant << 16u;
  if (next >= before) {
    return at + hls_share(next - before, chroma);
  }
  return (at + HLS_TURN - hls_share(before - next, chroma)) % HLS_TURN;
}

// Where colour c lies.
fn hls_of(c: vec3<u32>) -> Hls {
  let high = max(c.x, max(c.y, c.z));
  let low = min(c.x, min(c.y, c.z));
  let chroma = high - low;
  var hue = 0u;
  if (chroma > 0u) {
    if (high == c.x) {
      hue = hls_past(0u, c.y, c.z, chroma);
    } else if (high == c.y) {
      hue = hls_past(2u, c.z, c.x, chroma);
    } else {
      hue = hls_past(4u, c.x, c.y, chroma);
    }
  }
  return Hls(hue, high + low, chroma);
}

// The colour that lies at `at`.
fn hls_colour(at: Hls) -> vec3<u32> {
  let hues = (vec3<u32>(at.hue) + vec3<u32>(0u, 0x40000u, 0x20000u)) % vec3<u32>(HLS_TURN);
  let ramps = vec3<u32>(clamp(
    abs(vec3<i32>(hues) - vec3<i32>(0x30000)) - vec3<i32>(0x10000),
    vec3<i32>(0), vec3<i32>(0x10000),
  ));
  let up = vec3<u32>(
    hls_part(at.chroma, ramps.x), hls_part(at.chroma, ramps.y), hls_part(at.chroma, ramps.z),
  );
  return (vec3<u32>(at.light - at.chroma + 1u) + 2u * up) >> vec3<u32>(1u);
}
