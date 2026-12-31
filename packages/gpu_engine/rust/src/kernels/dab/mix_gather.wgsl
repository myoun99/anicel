// The points of the canvas a mixing brush's steps read (mix.wgsl), gathered
// off the pages tiles are kept on: each pixel `apart` along a tile's rows
// and columns, `words` of it — one of the cel's, two of the stroke's planes.
// A tile a workgroup row deep, 64 points a workgroup.
//
// Needs shared/tile.wgsl and `gather_word` before it: a word of a pixel of
// the tile in a slot of the k-th page bound, as mix.rs has it read — a
// stored tile's by `stored_word`, a stroke's planes' as they are kept.

// A tile a row: the page's binding, its slot there, and its points' slot.
@group(0) @binding(0) var<storage, read> gather_plan: array<u32>;
@group(0) @binding(1) var<storage, read_write> gathered: array<u32>;
// Where the pass's tiles start; how many pixels apart, and the points of a
// tile's side; and how many words a pixel and where they go.
@group(0) @binding(2) var<uniform> gather_run: array<vec4<u32>, 2>;

@compute @workgroup_size(64)
fn gather(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let apart = gather_run[0].y;
  let side = gather_run[0].z;
  let words = gather_run[0].w;
  let point = group.x * 64u + lane;
  if (point >= side * side) {
    return;
  }
  let tile = (gather_run[0].x + group.y) * 3u;
  let texel = tile_texel((point % side) * apart, (point / side) * apart);
  let to = gather_run[1].x + (gather_plan[tile + 2u] * side * side + point) * words;
  for (var word = 0u; word < words; word += 1u) {
    gathered[to + word] = gather_word(gather_plan[tile], gather_plan[tile + 1u], texel, word);
  }
}
