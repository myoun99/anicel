// Light, as far as a channel's value stands for it: a curve kept as a table,
// for the laws of one pixel that work in it — what glass.wgsl and
// vibrance.wgsl need before them.
//
// ⛔NO CURVE IS DEFINED HERE — the app makes the table
// (`core/light_table.dart`, which runs the same steps). It is 257 words, the
// light at each 256th of the way from black to white, 2^24 at one and each
// more than the one before, its host reads through
//   fn table_word(at: u32) -> u32
//
// Between two places it is a line, and coming back out is the same line read
// the other way, in integers: every device gives the same number.

const LIGHT_PLACES: u32 = 256u;

// The light a channel of `value`, 65535 at one, stands for: 65535 as 65536,
// so that white falls on the last place.
fn light_of(value: u32) -> u32 {
  let on = value + (value >> 15u);
  let past = on & 0xffu;
  let low = table_word(on >> 8u);
  if (past == 0u) {
    return low;
  }
  return low + (((table_word((on >> 8u) + 1u) - low) * past + 128u) >> 8u);
}

// The last place but white's whose light is no more than `light`, of a curve
// of 257 words, as a light's are, that begins at the table's `first`.
fn curve_place(first: u32, light: u32) -> u32 {
  var at = 0u;
  for (var step = LIGHT_PLACES >> 1u; step > 0u; step >>= 1u) {
    if (table_word(first + at + step) <= light) {
      at += step;
    }
  }
  return at;
}

// The value `light` is shown by, white where it is all there is or more.
fn light_value(light: u32) -> u32 {
  if (light >= table_word(LIGHT_PLACES)) {
    return 65535u;
  }
  let at = curve_place(0u, light);
  let low = table_word(at);
  let gap = table_word(at + 1u) - low;
  let on = (at << 8u) + (((light - low) << 8u) + (gap >> 1u)) / gap;
  return select(on, on - 1u, on > 32768u);
}

// As much of `light`, 2^24 at one, as `share` of 2^16 is — its high bits and
// its low twelve apart, each product below 2^32: a light under 2^26 by a
// share under four whole ones, one under 2^28 by a whole one.
//
// ⛔THE LOW ONE'S SHARE HAS NOUGHT ADDED — a light's top two bits, which it
// never has. Where a shader knows a share, one written into it, and adds two
// parts or three, an Adreno 740's compiler gets that product wrong: 2,048
// colours of 2,057 went out of OKLab wrong by up to 135 of 2^18 (검증/메인PC
// 2026-12-26, card effects-made-our-own-way). Added to the high one's alone,
// or the three put in a vector, it goes wrong as before.
fn light_part(light: u32, share: u32) -> u32 {
  let low = (light & 0xfffu) * (share + (light >> 30u));
  return ((light >> 12u) * share + (low >> 12u) + 8u) >> 4u;
}
