// A coverage mask's finishing passes, by gpu-int-spec-canvas 1b S2: a
// generation of the 4-neighbour grow or shrink (S2a), the boundary soften
// (S2c), and the feather (S2b): the 3-4 chamfer distance relaxed a
// generation at a time, then the ramp over it. The fill's gap close
// measures by the same distances. ↩️The app spelled each in Dart beside
// these: the distance (chamferDistance34) till 2026-11-14, the grow
// (dilateMask4) and the fill's soften (softenMaskBoundary) till
// 2026-11-15, when an area's finish came here as the bucket's had.
//
// A mask is a plane of bytes over its box, `width` × `height`, four to a
// word with the leftmost in the low byte, each row `stride` words — the
// app's Uint8List row after row. A distance plane holds two 16-bit
// distances to a word the same way, a row `(width + 1) / 2` words. Past
// the box there is nothing: a byte reads 0 there and a distance is no
// neighbour, as at the edge of the app's buffer. Every pass reads one
// plane and puts another, so a pixel never reads what its neighbour put
// in the same pass.
//
// ⚠️A row past the box's last is past the plane, where DX12 reads 0 and
// drops a write — so the tests here cannot see the box's guards on rows
// there; Metal clamps the index instead.
//
// Needs shared/wide.wgsl and byte.wgsl before it; defines byte.wgsl's
// `mask_word`.

// The box, and the feather's ramp: 3 chamfer units a pixel, Q.8.
struct Mask {
  width: u32,
  height: u32,
  stride: u32,
  ramp: u32,
  // Whether the soften keeps inside the outline (`mask_softened`): the
  // selection's does, the fill's does not.
  inside_outline_only: u32,
  // Where a distance starts — the byte of the pixels it is measured from,
  // and the distance the box's edge lies at. The selection's feather
  // measures from what is out, its edge 3 (a pixel on it ramps as if the
  // one past it were out); the fill's gap close from what may not fill
  // and then from what it flooded, with no edge — u32's most, which no
  // distance passes (the canvas edge is no barrier).
  zero_when: u32,
  border: u32,
  // The window a crop takes (`mask_crop`); every other pass runs over the
  // window its threads' `z` names.
  window: u32,
}

// The farthest distance: what a pixel no source reaches holds.
const MASK_FAR: u32 = 60000u;

@group(0) @binding(0) var<uniform> mask: Mask;
@group(0) @binding(1) var<storage, read> bytes_in: array<u32>;
@group(0) @binding(2) var<storage, read_write> bytes_out: array<u32>;
@group(0) @binding(3) var<storage, read> distances_in: array<u32>;
@group(0) @binding(4) var<storage, read_write> distances_out: array<u32>;
// The boxes of the box a pass runs over — left, top, right, bottom, in
// pixels, right and bottom past it: the whole box, or the tiles an area
// reaches (`MaskPasses::fill`'s `over`).
@group(0) @binding(5) var<storage, read> windows: array<vec4<u32>>;

// Whether (x, y) is in the box — a negative wraps past either side.
fn mask_inside(x: i32, y: i32) -> bool {
  return u32(x) < mask.width && u32(y) < mask.height;
}

fn mask_word(at: u32) -> u32 {
  return bytes_in[at];
}

// The byte at (x, y); 0 past the box.
fn mask_byte(x: i32, y: i32) -> u32 {
  return mask_byte_of(MaskPlane(0u, mask.width, mask.height, mask.stride), u32(x), u32(y));
}

// The distance at (x, y), inside the box.
fn mask_distance(x: i32, y: i32) -> u32 {
  let word = distances_in[u32(y) * ((mask.width + 1u) / 2u) + u32(x) / 2u];
  return (word >> (u32(x) % 2u * 16u)) & 0xffffu;
}

// The four side neighbours of (x, y): left, right, up, down.
fn mask_sides(x: i32, y: i32) -> vec4<u32> {
  return vec4<u32>(mask_byte(x - 1, y), mask_byte(x + 1, y), mask_byte(x, y - 1), mask_byte(x, y + 1));
}

// A grow's generation: a pixel in keeps its byte; one out that touches one
// in on a side comes in whole.
fn mask_grown(x: i32, y: i32) -> u32 {
  let centre = mask_byte(x, y);
  if (centre != 0u) {
    return centre;
  }
  return select(0u, 255u, any(mask_sides(x, y) != vec4<u32>(0u)));
}

// A shrink's generation: a pixel touching one out on a side — past the
// box is out — goes out; the rest keep their byte, and one out its 0.
fn mask_shrunk(x: i32, y: i32) -> u32 {
  return select(mask_byte(x, y), 0u, any(mask_sides(x, y) == vec4<u32>(0u)));
}

// The boundary soften: (3 · centre + sides) / 7, rounded — 7 being odd, a
// sum is never a half over it, so + 3 rounds it as the app's double
// rounding does. A pixel whose four sides are its own sums to its own byte
// (the app skips it). ⚠️THE SELECTION'S INSIDE THE OUTLINE ONLY (유저
// 2026-08-27, after looking at TVPaint: 「애초 tvp 보니까 **선택의 aa가 선택
// 바깥에 걸리는게 아니라 선택 안쪽에 걸고있는거같거든**?」): it never rises
// past the pixel's own byte, so a selection lifts no ring of its
// neighbour's art — since #1288 a pixel the mask touches at all travels
// whole. ⛔The fill's rises (canvas_flood_fill.dart's ⛔UNCLAMPED): paint
// that stops dead on the outline reads as a hard edge, so its ramp goes a
// pixel past it. ⛔SO THE TWO ARE NOT ONE ANSWER (the card that opened it:
// 「억지로 하나로 만들면 안 된다 — 뜻이 둘이다」) — the arithmetic is shared and
// the clamp is an argument. ↩️The app spelled the selection's in Dart too
// (softenMaskBoundary's `insideOutlineOnly`) till 2026-11-14.
//
// 🚨THE BOX'S EDGE IS NO EDGE OF A FILL: past it lies what the pixel on it
// is, for the box is as far as the picture goes (F-747) — inside that, a
// fill's crop holds a pixel past its ramp. ↩️Till 2026-12-24 nothing was
// there, and a fill that took a whole canvas left its outermost pixels at
// 219 of 255.
fn mask_softened(x: i32, y: i32) -> u32 {
  let centre = mask_byte(x, y);
  var sides = mask_sides(x, y);
  if (mask.inside_outline_only == 0u) {
    let inside = vec4<bool>(
      mask_inside(x - 1, y),
      mask_inside(x + 1, y),
      mask_inside(x, y - 1),
      mask_inside(x, y + 1),
    );
    sides = select(vec4<u32>(centre), sides, inside);
  }
  let around = sides.x + sides.y + sides.z + sides.w;
  let softened = (3u * centre + around + 3u) / 7u;
  return select(softened, min(softened, centre), mask.inside_outline_only != 0u);
}

// The feather's alpha at (x, y): nothing out; in, its distance over the
// ramp, rounded — or whole at the ramp and past it, which spares the
// division a ramp of 0 (a feather under half a Q.8 step); at the ramp the
// division would be 255 as well.
fn mask_feathered(x: i32, y: i32) -> u32 {
  if (mask_byte(x, y) == 0u) {
    return 0u;
  }
  let distance = mask_distance(x, y);
  if (distance * 256u >= mask.ramp) {
    return 255u;
  }
  return wide_divr(Wide(distance * 65280u, 0u), Wide(mask.ramp, 0u), 8u);
}

// A thread puts a word: four bytes, or two distances. Each entry below
// calls only the function its pass reads by, so its pipeline binds only
// the planes that pass reads and puts (a WGSL entry binds whatever its
// calls reach).

// Pixel `k` of the word thread `id` puts, `per` to a word: its (x, y) —
// past the box's last column where the row's last word is not full. A
// thread stops there for its work alone: what it put would land in the
// row's padding, which no pass reads.
fn mask_pixel(id: vec3<u32>, k: u32, per: u32) -> vec2<i32> {
  return vec2<i32>(i32(id.x * per + k), i32(id.y));
}

// The word of the box thread `thread` puts, `per` pixels to a word: in the
// window its `z` names, on from the window's first word and row — past
// every word of a row where it lies past that window, so it puts none. A
// word a window's edge crosses is put whole, by each window it lies in: a
// pass puts what it reads, so each puts the same.
fn mask_windowed(thread: vec3<u32>, per: u32) -> vec3<u32> {
  let window = windows[thread.z];
  let x = window.x / per + thread.x;
  let y = window.y + thread.y;
  let inside = x < (window.z + per - 1u) / per && y < window.w;
  return vec3<u32>(select(0xffffffffu, x, inside), y, 0u);
}

fn mask_put_byte_words(id: vec3<u32>) -> bool {
  return id.x < mask.stride && id.y < mask.height;
}

const MASK_GROW: u32 = 0u;
const MASK_SHRINK: u32 = 1u;
const MASK_SOFTEN: u32 = 2u;

// A grow, shrink or soften's word.
fn mask_put_stencil(id: vec3<u32>, kind: u32) {
  if (!mask_put_byte_words(id)) {
    return;
  }
  var word = 0u;
  for (var k = 0u; k < 4u; k++) {
    let at = mask_pixel(id, k, 4u);
    if (u32(at.x) >= mask.width) {
      break;
    }
    var byte: u32;
    switch (kind) {
      case MASK_GROW: {
        byte = mask_grown(at.x, at.y);
      }
      case MASK_SHRINK: {
        byte = mask_shrunk(at.x, at.y);
      }
      default: {
        byte = mask_softened(at.x, at.y);
      }
    }
    word = word | (byte << (k * 8u));
  }
  bytes_out[id.y * mask.stride + id.x] = word;
}

@compute @workgroup_size(8, 8, 1)
fn mask_grow(@builtin(global_invocation_id) thread: vec3<u32>) {
  mask_put_stencil(mask_windowed(thread, 4u), MASK_GROW);
}

@compute @workgroup_size(8, 8, 1)
fn mask_shrink(@builtin(global_invocation_id) thread: vec3<u32>) {
  mask_put_stencil(mask_windowed(thread, 4u), MASK_SHRINK);
}

@compute @workgroup_size(8, 8, 1)
fn mask_soften(@builtin(global_invocation_id) thread: vec3<u32>) {
  mask_put_stencil(mask_windowed(thread, 4u), MASK_SOFTEN);
}

@compute @workgroup_size(8, 8, 1)
fn mask_feather(@builtin(global_invocation_id) thread: vec3<u32>) {
  let id = mask_windowed(thread, 4u);
  if (!mask_put_byte_words(id)) {
    return;
  }
  var word = 0u;
  for (var k = 0u; k < 4u; k++) {
    let at = mask_pixel(id, k, 4u);
    if (u32(at.x) >= mask.width) {
      break;
    }
    word = word | (mask_feathered(at.x, at.y) << (k * 8u));
  }
  bytes_out[id.y * mask.stride + id.x] = word;
}

// A distance's start: 0 where the byte is `zero_when`, the farthest
// elsewhere, and on the box's edge no farther than `border`.
fn mask_seeded(x: i32, y: i32) -> u32 {
  var distance = select(MASK_FAR, 0u, mask_byte(x, y) == mask.zero_when);
  let edge = x == 0 || y == 0 || u32(x) + 1u == mask.width || u32(y) + 1u == mask.height;
  if (edge) {
    distance = min(distance, mask.border);
  }
  return distance;
}

// A generation of the chamfer: the least of the pixel's own distance and,
// over the 3 × 3 about it, each in the box 3 across a side or 4 across a
// corner on — the pixel itself among them, never nearer than its own, so
// a distance never grows past MASK_FAR. Run to its end it is the app's two
// passes, byte for byte (대조 ② closed 11-05: 6000 random masks).
// A distance past the box is no neighbour, as the app's passes read none
// past its edge. The selection cannot see that — its edge starts at 3, no
// farther than a step from anything — but the gap close starts no edge,
// and a pixel at the end of a row would read the row's padding.
fn mask_relaxed(x: i32, y: i32) -> u32 {
  var best = mask_distance(x, y);
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      if (mask_inside(x + dx, y + dy)) {
        let step = select(3u, 4u, dx != 0 && dy != 0);
        best = min(best, mask_distance(x + dx, y + dy) + step);
      }
    }
  }
  return best;
}

fn mask_put_distance_words(id: vec3<u32>) -> bool {
  return id.x < (mask.width + 1u) / 2u && id.y < mask.height;
}

fn mask_distance_word(id: vec3<u32>) -> u32 {
  return id.y * ((mask.width + 1u) / 2u) + id.x;
}

@compute @workgroup_size(8, 8, 1)
fn mask_seed(@builtin(global_invocation_id) thread: vec3<u32>) {
  let id = mask_windowed(thread, 2u);
  if (!mask_put_distance_words(id)) {
    return;
  }
  var word = 0u;
  for (var k = 0u; k < 2u; k++) {
    let at = mask_pixel(id, k, 2u);
    if (u32(at.x) >= mask.width) {
      break;
    }
    word = word | (mask_seeded(at.x, at.y) << (k * 16u));
  }
  distances_out[mask_distance_word(id)] = word;
}

@compute @workgroup_size(8, 8, 1)
fn mask_relax(@builtin(global_invocation_id) thread: vec3<u32>) {
  let id = mask_windowed(thread, 2u);
  if (!mask_put_distance_words(id)) {
    return;
  }
  var word = 0u;
  for (var k = 0u; k < 2u; k++) {
    let at = mask_pixel(id, k, 2u);
    if (u32(at.x) >= mask.width) {
      break;
    }
    word = word | (mask_relaxed(at.x, at.y) << (k * 16u));
  }
  distances_out[mask_distance_word(id)] = word;
}

// A crop: the bytes of the window `mask.window` names, as a plane of their
// own over that window — its rows of whole words, the leftmost byte low,
// as every mask is laid.
@compute @workgroup_size(8, 8, 1)
fn mask_crop(@builtin(global_invocation_id) id: vec3<u32>) {
  let window = windows[mask.window];
  let width = window.z - window.x;
  let stride = (width + 3u) / 4u;
  if (id.x >= stride || id.y >= window.w - window.y) {
    return;
  }
  var word = 0u;
  for (var k = 0u; k < 4u; k++) {
    let x = id.x * 4u + k;
    if (x >= width) {
      break;
    }
    word = word | (mask_byte(i32(window.x + x), i32(window.y + id.y)) << (k * 8u));
  }
  bytes_out[id.y * stride + id.x] = word;
}
