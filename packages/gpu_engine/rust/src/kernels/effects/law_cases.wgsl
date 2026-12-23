// A law of one straight pixel run on cases a test hands in — `law_16`,
// which the test writes from the law's own kernel, appended to it there
// (`tests.rs`'s `law`). A case is the law's `LAW_WORDS` words, then the
// pixel on the 16-bit scale as two words (blend_pack16's); two words come
// out. Every case has the one table, for a law that has none a word unread.

@group(0) @binding(0) var<storage, read> law_table: array<u32>;
@group(0) @binding(1) var<storage, read> cases: array<u32>;
@group(0) @binding(2) var<storage, read_write> results: array<u32>;

var<private> law_from: u32;

fn law_word(at: u32) -> u32 {
  return cases[law_from + at];
}

fn table_word(at: u32) -> u32 {
  return law_table[at];
}

@compute @workgroup_size(64)
fn run_law(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 2u + 1u >= arrayLength(&results) || arrayLength(&law_table) == 0u) {
    return;
  }
  law_from = i * (LAW_WORDS + 2u);
  let pixel = blend_unpack16(vec2<u32>(law_word(LAW_WORDS), law_word(LAW_WORDS + 1u)));
  let pair = blend_pack16(law_16(pixel));
  results[i * 2u] = pair.x;
  results[i * 2u + 1u] = pair.y;
}
