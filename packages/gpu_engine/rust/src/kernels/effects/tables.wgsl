// Each channel of one straight pixel through a table of its own: fx Levels,
// a colour effect whose every channel is answered by that channel alone
// (card levels-shadow-and-choker-join-the-fx-list).
//
// ⛔NO LEVEL IS DEFINED HERE — the app makes the tables from the effect
// (`core/channel_tables.dart`, which runs the same steps over the one pixel
// the eyedropper reads); this reads them. Four tables, red's, green's,
// blue's and the alpha's, of 256 entries — what each byte comes out as, on
// the 16-bit scale —, two a word, the lower first, through
//   fn table_word(at: u32) -> u32
//
// Between two bytes — a pixel a blur or a colour hands on unrounded — it is
// as far between their two entries, in integers, so every device gives the
// same number.

const TABLE_WORDS: u32 = 128u;

fn table_entry(table: u32, at: u32) -> u32 {
  return (table_word(table * TABLE_WORDS + (at >> 1u)) >> ((at & 1u) * 16u)) & 0xffffu;
}

// `value`, 65535 at one, through table `table`. At most 257 · 65535 + 128 in
// a word; a value past a byte's is under white's, so there is an entry after.
fn table_16(table: u32, value: u32) -> u32 {
  let at = value / 257u;
  let past = value - at * 257u;
  if (past == 0u) {
    return table_entry(table, at);
  }
  return (table_entry(table, at) * (257u - past) + table_entry(table, at + 1u) * past + 128u) / 257u;
}

// `pixel`, straight, through the four. A clear one is black before it is
// made to show, whatever its bytes hold — or stays clear, where not `shows`.
fn tables_16(pixel: vec4<u32>, shows: bool) -> vec4<u32> {
  if (pixel.w == 0u && !shows) {
    return vec4<u32>(0u);
  }
  let colour = select(pixel.xyz, vec3<u32>(0u), pixel.w == 0u);
  return vec4<u32>(
    table_16(0u, colour.x),
    table_16(1u, colour.y),
    table_16(2u, colour.z),
    table_16(3u, pixel.w),
  );
}
