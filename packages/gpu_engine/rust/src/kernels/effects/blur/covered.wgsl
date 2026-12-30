// How much of each pixel its picture covers, as an alpha of no colour
// (colour.rs): what fx Roughen Edges tells a picture's edge by (depth.wgsl).
//
// An alpha is how much of a pixel is covered (Porter and Duff, "Compositing
// digital images", 1984) — of an opaque picture. Of one that shows through it
// is as much of that as the most opaque pixel beside it is; and it is an
// edge's alone: where nothing within two pixels is clear, a pixel is covered
// whole however faint it is. So flat paint is as whole as opaque paint, and
// where one paint meets another, or fades, is no edge but where it ends.
//
// ⛔NOTHING IS DEFINED HERE — the app makes the word (`core/round_law.dart`):
//   0  how opaque a pixel is, of the 16-bit scale, that is not clear
//
// Needs held.wgsl before it.

fn covered_at(at: vec2<i32>) -> vec4<u32> {
  let clear = law_word(0u);
  let own = held_seen(at).w;
  var most = own;
  var least = own;
  for (var down = -1; down <= 1; down++) {
    for (var across = -1; across <= 1; across++) {
      let one = held_seen(at + vec2<i32>(across, down)).w;
      most = max(most, one);
      least = min(least, one);
    }
  }
  for (var by = -2; by <= 2; by += 4) {
    least = min(least, held_seen(at + vec2<i32>(by, 0)).w);
    least = min(least, held_seen(at + vec2<i32>(0, by)).w);
  }
  let of_most = (own * W_ONE + most / 2u) / max(most, 1u);
  let covers = select(W_ONE, of_most, least < clear);
  return vec4<u32>(0u, 0u, 0u, select(0u, covers, own >= clear));
}
