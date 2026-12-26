// The most, or the least, of a picture within so far of each pixel
// (colour.rs, disc.rs): how fx Simple Choker lets a matte grow and shrink,
// and fx Luma Key its edge — the dilation and the erosion of a picture by a
// round flat element (Serra, "Image Analysis and Mathematical Morphology",
// 1982). What is half clear stays so: an edge goes, and what it bounds is as
// it was.
//
// How opaque a pixel is, is what is compared, and its colour comes with it:
// the nearest of those as opaque, so a line grows in its own colour.
//
// A pixel is so far from the ones about it as their middles are, and a
// radius between two of those is a mean: of the most within each radius from
// it to a pixel more, so an edge goes by as much as it is told and stays as
// hard as it was. The table has the pixels about, the nearest first, and how
// much of that pixel lies past each before the next — nothing but its last
// where a far disc is laid as several, one over what the other made
// (`RoundLaw.choke` has the pixels of each).
//
// Its words: whether the most is wanted (1) or the least (0), and how many
// pixels its table has. Its table, for each: how far to the right it lies
// and, 16 bits up, down; and its part, of 65536.
//
// Needs round.wgsl before it.

fn disc_at(at: vec2<i32>) -> vec4<u32> {
  let grows = law_word(0u) == 1u;
  var found = round_read(at);
  var made = vec4<u32>(0u);
  for (var i = 0u; i < law_word(1u); i++) {
    let lies = bitcast<i32>(table_word(2u * i));
    let pixel = round_read(at + vec2<i32>(extractBits(lies, 0u, 16u), lies >> 16u));
    found = select(found, pixel, select((pixel.w < found.w), (pixel.w > found.w), grows));
    // The parts are 65536 in all, so this is 65535 · 65536 at most.
    made += found * table_word(2u * i + 1u);
  }
  return (made + 32768u) >> vec4<u32>(16u);
}
