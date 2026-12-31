// A mixing brush's colour, a dab at a time (밑바탕 혼색 — the law beside
// `BrushGroundColorMixer`). The brush carries a colour and how thick it is:
// each step reads the canvas under its dab AS IT STANDS THERE — the cel, and
// over it all the stroke has laid before that dab —, moves what the brush
// carries toward it, and lays a blend of that and the drawing colour.
//
// 🚨AS IT STANDS, NOT AS THE STROKE BEGAN (card a-mixing-brush-mixes-as-
// clip-studio-does, 2027-01-01; 🗣️유저 「기본적으로 다 클튜대로」): fitted to
// seven of Clip Studio's strokes over a black band, nothing that reads the
// cel as it was comes near them — a brush dragged on lifts its own paint
// again.
//
// One workgroup walks the steps in the stroke's order. It keeps the canvas
// under them as POINTS, a lattice of the canvas's own pixels (mix.rs), each
// the cel's pixel and the stroke's: a step sums the points its dab covers,
// 64 lanes together; lane 0 moves what the brush carries, logs what the step
// lays and colours the pile's records that name it; and those dabs are laid
// on the points by the pile's own law (dab.wgsl), for the steps after it.
// The pile then lays them on the stroke's planes, and stands at each point
// where this left it — so a stroke is one stroke however its dabs are cut
// into piles.
//
// Needs dab.wgsl before it, its plan writable.

// The mix's plan: its head; a row of the table a tile of the box the points
// lie in; the steps; and the pile's dabs, in their order.
@group(0) @binding(1) var<storage, read> mix_plan: array<u32>;
// The points (mix_gather.wgsl): the cel's pixel of each, a stored word, tile
// after tile of the table's slots; from MIX_HEAD_INK the stroke's, two words
// each as its planes hold one.
@group(0) @binding(2) var<storage, read_write> mix_points: array<u32>;
// The stroke's book: what the brush carries as the last step left it — red,
// green and blue, and how thick, 0 for none —, and from
// MIX_BOOK_LOG what each step of the stroke laid, ARGB as the app's dabs
// hold a colour.
@group(0) @binding(3) var<storage, read_write> mix_book: array<u32>;
// The steps this pass takes: the first, and past the last.
@group(0) @binding(4) var<uniform> mix_run: vec4<u32>;

const MIX_LANES: u32 = 64u;
const MIX_NONE: u32 = 0xffffffffu;

const MIX_HEAD_STEPS: u32 = 0u;
const MIX_HEAD_FIRST: u32 = 1u;
const MIX_HEAD_STEPS_AT: u32 = 2u;
const MIX_HEAD_RECORDS_AT: u32 = 3u;
// The records before the first that waits for a step of this run: laid
// before any reads.
const MIX_HEAD_AHEAD: u32 = 4u;
// The box of tiles the table has a row of each of: its first column and row,
// and how many across.
const MIX_HEAD_COLUMN: u32 = 5u;
const MIX_HEAD_ROW: u32 = 6u;
const MIX_HEAD_ACROSS: u32 = 7u;
// How many pixels apart the points are kept, and those of a tile's side.
const MIX_HEAD_PITCH: u32 = 8u;
const MIX_HEAD_SIDE: u32 = 9u;
const MIX_HEAD_INK: u32 = 10u;
const MIX_HEAD_WORDS: u32 = 11u;

// A tile of the box: its points' slot, MIX_NONE where no step reads it, and
// where its first pixel lies on the paper, across and down.
const MIX_TILE_SLOT: u32 = 0u;
const MIX_TILE_PAPER_ACROSS: u32 = 1u;
const MIX_TILE_PAPER_DOWN: u32 = 2u;
const MIX_TILE_WORDS: u32 = 3u;

// A step: its circle's centre — from the centre of the first pixel it reads
// — and its radius, floats' bits; the drawing colour's
// three bytes, red lowest, and its alpha; 絵の具量, how far it moves what the
// brush carries, 絵の具濃度 and the stroke's opacity, floats' bits; the first
// of the pixels it reads, how many across and down, and how far apart; and
// where the records end that wait for no step after it.
const MIX_STEP_X: u32 = 0u;
const MIX_STEP_Y: u32 = 1u;
const MIX_STEP_RADIUS: u32 = 2u;
const MIX_STEP_COLOUR: u32 = 3u;
const MIX_STEP_ALPHA: u32 = 4u;
const MIX_STEP_PAINT: u32 = 5u;
const MIX_STEP_PULL: u32 = 6u;
const MIX_STEP_DENSITY: u32 = 7u;
const MIX_STEP_OVER: u32 = 8u;
const MIX_STEP_LEFT: u32 = 9u;
const MIX_STEP_TOP: u32 = 10u;
const MIX_STEP_WIDE: u32 = 11u;
const MIX_STEP_TALL: u32 = 12u;
const MIX_STEP_APART: u32 = 13u;
const MIX_STEP_RECORDS: u32 = 14u;
const MIX_STEP_WORDS: u32 = 15u;

// A record: its place in the pile's plan; the step whose colour it lays,
// MIX_NONE for its own; and the points its dab reaches that a step after it
// may read — the first pixel, how many across and down, and how far apart.
const MIX_RECORD_AT: u32 = 0u;
const MIX_RECORD_STEP: u32 = 1u;
const MIX_RECORD_LEFT: u32 = 2u;
const MIX_RECORD_TOP: u32 = 3u;
const MIX_RECORD_WIDE: u32 = 4u;
const MIX_RECORD_TALL: u32 = 5u;
const MIX_RECORD_APART: u32 = 6u;
const MIX_RECORD_WORDS: u32 = 7u;

const MIX_BOOK_HELD: u32 = 3u;
const MIX_BOOK_LOG: u32 = 8u;

// How much bare canvas under a dab weighs against the ink there where the
// brush takes the ink's colour: 1 is by the share the ink covers.
// 🔬Fitted with the app's numbers (`brush_ground_color_mixing.dart`).
const MIX_BARE: f32 = 0.5;

var<workgroup> mix_sums: array<vec4<f32>, 64>;
var<workgroup> mix_counts: array<u32, 64>;

fn mix_float(at: u32) -> f32 {
  return bitcast<f32>(mix_plan[at]);
}

// The three bytes of `colour`, red lowest.
fn mix_unpack(colour: u32) -> vec3<f32> {
  return vec3<f32>(
    f32(colour & 0xffu),
    f32((colour >> 8u) & 0xffu),
    f32((colour >> 16u) & 0xffu),
  );
}

// A value on 0..=255 rounded half up, as the app's `round` takes one.
fn mix_byte(value: f32) -> u32 {
  return u32(clamp(floor(value + 0.5), 0.0, 255.0));
}

// The table's row of the tile pixel (x, y) is on, or MIX_NONE where no step
// reads it.
fn mix_tile(x: i32, y: i32) -> u32 {
  let column = u32((x >> 7u) - bitcast<i32>(mix_plan[MIX_HEAD_COLUMN]));
  let row = u32((y >> 7u) - bitcast<i32>(mix_plan[MIX_HEAD_ROW]));
  let across = mix_plan[MIX_HEAD_ACROSS];
  let tile = MIX_HEAD_WORDS + (row * across + column) * MIX_TILE_WORDS;
  if (column >= across || tile >= mix_plan[MIX_HEAD_STEPS_AT] || mix_plan[tile + MIX_TILE_SLOT] == MIX_NONE) {
    return MIX_NONE;
  }
  return tile;
}

// The point of pixel (x, y), on the tile of the table's row `tile`.
fn mix_point(tile: u32, x: i32, y: i32) -> u32 {
  let pitch = mix_plan[MIX_HEAD_PITCH];
  let side = mix_plan[MIX_HEAD_SIDE];
  let across = (u32(x) & 127u) / pitch;
  let down = (u32(y) & 127u) / pitch;
  return (mix_plan[tile + MIX_TILE_SLOT] * side + down) * side + across;
}

// What the paper stands at pixel (x, y), on the tile of the row `tile`.
fn mix_paper(tile: u32, x: i32, y: i32) -> u32 {
  if (plan[HEAD_PAPER] == NO_TABLE) {
    return 0u;
  }
  let phase = vec2<u32>(mix_plan[tile + MIX_TILE_PAPER_ACROSS], mix_plan[tile + MIX_TILE_PAPER_DOWN]);
  return dab_paper_from(phase, u32(x) & 127u, u32(y) & 127u);
}

fn mix_ink(point: u32) -> vec4<u32> {
  let at = mix_plan[MIX_HEAD_INK] + 2u * point;
  return blend_unpack16(vec2<u32>(mix_points[at], mix_points[at + 1u]));
}

// The canvas at pixel (x, y): the cel, and over it the stroke as it is shown
// — under its paper, at its opacity `over`.
fn mix_canvas(x: i32, y: i32, over: u32) -> vec4<u32> {
  let tile = mix_tile(x, y);
  if (tile == MIX_NONE) {
    return vec4<u32>(0u);
  }
  let point = mix_point(tile, x, y);
  let ink = mix_ink(point);
  let shown = blend_mul(stroke_papered(ink.w, mix_paper(tile, x, y)), over);
  return blend_composite(BLEND_NORMAL, vec4<u32>(ink.xyz, shown), blend_unpack8(mix_points[point]));
}

// The dab of the record at `record` laid on its points that are this lane's.
fn mix_lay(record: u32, lane: u32) {
  let at = mix_plan[record + MIX_RECORD_AT];
  if ((plan[at + DAB_FLAGS] & DAB_SECOND) != 0u) {
    return;
  }
  let wide = mix_plan[record + MIX_RECORD_WIDE];
  let count = wide * mix_plan[record + MIX_RECORD_TALL];
  let apart = mix_plan[record + MIX_RECORD_APART];
  for (var each = lane; each < count; each += MIX_LANES) {
    let x = bitcast<i32>(mix_plan[record + MIX_RECORD_LEFT]) + i32((each % wide) * apart);
    let y = bitcast<i32>(mix_plan[record + MIX_RECORD_TOP]) + i32((each / wide) * apart);
    let tile = mix_tile(x, y);
    if (tile == MIX_NONE) {
      continue;
    }
    let point = mix_point(tile, x, y);
    let pair = blend_pack16(dab_lay(at, x, y, mix_ink(point), mix_paper(tile, x, y)));
    let ink = mix_plan[MIX_HEAD_INK] + 2u * point;
    mix_points[ink] = pair.x;
    mix_points[ink + 1u] = pair.y;
  }
}

// The record at `record` given the colour the step it names laid.
fn mix_colour(record: u32) {
  let at = mix_plan[record + MIX_RECORD_AT];
  let step = mix_plan[record + MIX_RECORD_STEP];
  if (step == MIX_NONE) {
    return;
  }
  let laid = mix_book[MIX_BOOK_LOG + step];
  plan[at + DAB_COLOUR] = ((laid >> 16u) & 0xffu) | (laid & 0xff00u) | ((laid & 0xffu) << 16u);
  plan[at + DAB_NORM] = (laid >> 24u) * 257u;
}

@compute @workgroup_size(64)
fn mix_steps(@builtin(local_invocation_index) lane: u32) {
  let first = mix_plan[MIX_HEAD_FIRST];
  let steps = mix_plan[MIX_HEAD_STEPS];
  let records = mix_plan[MIX_HEAD_RECORDS_AT];
  // Lane 0's alone: what the brush carries as the walk moves it.
  var carried = vec3<f32>(
    bitcast<f32>(mix_book[0]),
    bitcast<f32>(mix_book[1]),
    bitcast<f32>(mix_book[2]),
  );
  var held = bitcast<f32>(mix_book[MIX_BOOK_HELD]);
  // Where the next record stands: past those ahead of the run, laid by its
  // first pass; or past those of the step before this pass's first.
  var named = mix_plan[MIX_HEAD_AHEAD];
  if (mix_run.x > 0u) {
    named = mix_plan[mix_plan[MIX_HEAD_STEPS_AT] + (mix_run.x - 1u) * MIX_STEP_WORDS + MIX_STEP_RECORDS];
  } else {
    for (var record = lane; record < named; record += MIX_LANES) {
      mix_colour(records + record * MIX_RECORD_WORDS);
    }
    storageBarrier();
    if (steps > 0u) {
      for (var record = 0u; record < named; record += 1u) {
        mix_lay(records + record * MIX_RECORD_WORDS, lane);
        storageBarrier();
      }
    }
  }
  for (var step = mix_run.x; step < mix_run.y; step += 1u) {
    let at = mix_plan[MIX_HEAD_STEPS_AT] + step * MIX_STEP_WORDS;
    let centre = vec2<f32>(mix_float(at + MIX_STEP_X), mix_float(at + MIX_STEP_Y));
    let radius = mix_float(at + MIX_STEP_RADIUS);
    let over = u32(clamp(mix_float(at + MIX_STEP_OVER), 0.0, 1.0) * 65535.0 + 0.5);
    let left = bitcast<i32>(mix_plan[at + MIX_STEP_LEFT]);
    let top = bitcast<i32>(mix_plan[at + MIX_STEP_TOP]);
    let wide = mix_plan[at + MIX_STEP_WIDE];
    let points = wide * mix_plan[at + MIX_STEP_TALL];
    let apart = mix_plan[at + MIX_STEP_APART];
    var sum = vec4<f32>(0.0);
    var count = 0u;
    for (var each = lane; each < points; each += MIX_LANES) {
      let x = left + i32((each % wide) * apart);
      let y = top + i32((each / wide) * apart);
      let away = vec2<f32>(f32((each % wide) * apart), f32((each / wide) * apart)) - centre;
      if (dot(away, away) > radius * radius) {
        continue;
      }
      let pixel = vec4<f32>(mix_canvas(x, y, over)) / 257.0;
      let alpha = pixel.w / 255.0;
      sum += vec4<f32>(pixel.xyz * alpha, alpha);
      count += 1u;
    }
    mix_sums[lane] = sum;
    mix_counts[lane] = count;
    workgroupBarrier();
    for (var half = MIX_LANES / 2u; half > 0u; half = half / 2u) {
      if (lane < half) {
        mix_sums[lane] = mix_sums[lane] + mix_sums[lane + half];
        mix_counts[lane] = mix_counts[lane] + mix_counts[lane + half];
      }
      workgroupBarrier();
    }
    let past = mix_plan[at + MIX_STEP_RECORDS];
    if (lane == 0u) {
      let drawing = mix_unpack(mix_plan[at + MIX_STEP_COLOUR]);
      let pull = mix_float(at + MIX_STEP_PULL);
      // The canvas under the dab: the ink's colour there, and the share of
      // the dab it covers. Bare canvas has no colour to lend.
      let whole = mix_sums[0];
      var cover = 0.0;
      if (mix_counts[0] > 0u && whole.w > 0.0) {
        cover = clamp(whole.w / f32(mix_counts[0]), 0.0, 1.0);
        let ink = whole.xyz / whole.w;
        let weight = cover / (cover + MIX_BARE * (1.0 - cover));
        // A brush that carries nothing has no colour to mix the ink into.
        carried = select(carried + (ink - carried) * (pull * weight), ink, held == 0.0);
      }
      held += (cover - held) * pull;
      // The drawing colour and what is carried, each by how much of it
      // there is.
      let paint = mix_float(at + MIX_STEP_PAINT);
      let lent = (1.0 - paint) * held;
      let much = paint + lent;
      var deposit = drawing;
      if (much > 0.0) {
        deposit = (drawing * paint + carried * lent) / much;
      }
      let density = mix_float(at + MIX_STEP_DENSITY);
      let thickness = density + (1.0 - density) * much;
      let alpha = mix_byte(f32(mix_plan[at + MIX_STEP_ALPHA]) * thickness);
      mix_book[MIX_BOOK_LOG + first + step] = alpha << 24u
        | mix_byte(deposit.x) << 16u
        | mix_byte(deposit.y) << 8u
        | mix_byte(deposit.z);
      for (var record = named; record < past; record += 1u) {
        mix_colour(records + record * MIX_RECORD_WORDS);
      }
    }
    storageBarrier();
    // Its dabs, for the steps after it.
    if (step + 1u < steps) {
      for (var record = named; record < past; record += 1u) {
        mix_lay(records + record * MIX_RECORD_WORDS, lane);
        storageBarrier();
      }
    }
    named = past;
  }
  if (lane == 0u) {
    mix_book[0] = bitcast<u32>(carried.x);
    mix_book[1] = bitcast<u32>(carried.y);
    mix_book[2] = bitcast<u32>(carried.z);
    mix_book[MIX_BOOK_HELD] = bitcast<u32>(held);
  }
}
