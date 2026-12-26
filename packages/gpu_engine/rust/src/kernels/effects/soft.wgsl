// How much of a pixel a shape takes by how far from its middle that lies,
// its edge softened or not: read off a table the app makes of it
// (`core/soft_edge.dart`'s `EdgeTable`, which runs the same steps over the
// one pixel the eyedropper reads), between two of its 65 numbers.
//
// Its host defines, over shared/wide.wgsl,
//   fn table_word(at: u32) -> u32

// The numbers one shape's table is, and the steps between them.
const SOFT_WORDS: u32 = 65u;
const SOFT_STEPS: u32 = 64u;

// How much of a pixel is taken, of 65535, `past` where the table that lies
// from its host's `first` word on begins, 1024 to the pixel, a pixel `each`
// of its steps, 2^24 to one: past either end what is there.
fn soft_taken(first: u32, past: i32, each: u32) -> u32 {
  let steps = wide_shr(wide_mul_u32(u32(max(past, 0)), each), 18u);
  let place = select(min(steps.x, SOFT_STEPS << 16u), SOFT_STEPS << 16u, steps.y != 0u);
  let at = min(place >> 16u, SOFT_STEPS - 1u);
  let on = i32((place - (at << 16u)) >> 2u);
  let low = i32(table_word(first + at));
  let high = i32(table_word(first + at + 1u));
  return u32(low + (((high - low) * on + 8192) >> 14u));
}
