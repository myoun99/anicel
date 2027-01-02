// A mixing brush's colour, a dab at a time (밑바탕 혼색 — the law beside
// `BrushGroundColorMixer`). The brush carries a colour and how thick it is:
// each step lays a blend of what it carries and the drawing colour, and moves
// what it carries toward the canvas under its dab AS THAT STOOD THERE before
// it — the cel as all the stroke's dabs before that one have moved it.
//
// 🚨AS IT STANDS, NOT AS THE STROKE BEGAN (card a-mixing-brush-mixes-as-
// clip-studio-does, 2027-01-01; 🗣️유저 「기본적으로 다 클튜대로」): fitted to
// seven of Clip Studio's strokes over a black band, nothing that reads the
// cel as it was comes near them — a brush dragged on lifts its own paint
// again.
//
// One workgroup walks the steps in the stroke's order. It keeps the canvas
// under them as POINTS, a lattice of the canvas's own pixels (mix.rs), each
// the stroke's picture there and how much its dabs have laid: a step sums the
// points its dab covers, 64 lanes together; lane 0 logs what the step lays,
// moves what the brush carries and colours the pile's records that name the
// step; and those dabs move the points by the pile's own law (dab.wgsl), for
// the steps after it.
// The pile then lays them on the stroke's planes, and stands at each point
// where this left it — so a stroke is one stroke however its dabs are cut
// into piles.
//
// Needs dab.wgsl before it, its plan writable.

// The mix's plan: its head; a row of the table a tile of the box the points
// lie in; the steps; and the pile's dabs, in their order.
@group(0) @binding(1) var<storage, read> mix_plan: array<u32>;
// The points (mix_gather.wgsl), tile after tile of the table's slots: the
// picture at each, two words as the stroke's planes hold a pixel; and from
// MIX_HEAD_LAID a word each, how much the dabs have laid there in its lower
// half, as the stroke's view holds it.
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
const MIX_HEAD_LAID: u32 = 10u;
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
// brush carries and 絵の具濃度, floats' bits; the first of the pixels it
// reads, how many across and down, and how far apart; and where the records
// end that wait for no step after it.
const MIX_STEP_X: u32 = 0u;
const MIX_STEP_Y: u32 = 1u;
const MIX_STEP_RADIUS: u32 = 2u;
const MIX_STEP_COLOUR: u32 = 3u;
const MIX_STEP_ALPHA: u32 = 4u;
const MIX_STEP_PAINT: u32 = 5u;
const MIX_STEP_PULL: u32 = 6u;
const MIX_STEP_DENSITY: u32 = 7u;
const MIX_STEP_LEFT: u32 = 8u;
const MIX_STEP_TOP: u32 = 9u;
const MIX_STEP_WIDE: u32 = 10u;
const MIX_STEP_TALL: u32 = 11u;
const MIX_STEP_APART: u32 = 12u;
const MIX_STEP_RECORDS: u32 = 13u;
const MIX_STEP_WORDS: u32 = 14u;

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
const MIX_BARE: f32 = 0.38;

var<workgroup> mix_sums: array<vec4<f32>, 64>;
var<workgroup> mix_counts: array<u32, 64>;

// What the brush carries: a colour, and how thick it is, 0 for none.
struct Carried {
  colour: vec3<f32>,
  held: f32,
}

// `was` moved by `pull` toward the canvas under a dab, its `count` points'
// sum `whole`: the ink's colour there, and the share of the dab it covers.
// Bare canvas has no colour to lend.
fn mix_picked(was: Carried, whole: vec4<f32>, count: u32, pull: f32) -> Carried {
  var to = was;
  var cover = 0.0;
  if (count > 0u && whole.w > 0.0) {
    cover = clamp(whole.w / (65535.0 * f32(count)), 0.0, 1.0);
    let ink = 255.0 * whole.xyz / whole.w;
    let weight = cover / (cover + MIX_BARE * (1.0 - cover));
    // A brush that carries nothing has no colour to mix the ink into.
    to.colour = select(was.colour + (ink - was.colour) * (pull * weight), ink, was.held == 0.0);
  }
  to.held += (cover - was.held) * pull;
  return to;
}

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

// The picture at `point`, premultiplied.
fn mix_picture(point: u32) -> vec4<u32> {
  return blend_unpack16(vec2<u32>(mix_points[2u * point], mix_points[2u * point + 1u]));
}

// The dab of the record at `record` on its points that are this lane's.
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
    let held = mix_plan[MIX_HEAD_LAID] + point;
    let laid = mix_points[held] & 0xffffu;
    let source = dab_source(at, x, y, laid, mix_paper(tile, x, y));
    if (source == NOTHING) {
      continue;
    }
    let pair = blend_pack16(dab_moved(at, source, mix_picture(point)));
    mix_points[2u * point] = pair.x;
    mix_points[2u * point + 1u] = pair.y;
    mix_points[held] = blend_alpha_over(source, laid);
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
  plan[at + DAB_COLOUR] = ((laid >> 16u) & 0xffu) | (laid & 0xff00ff00u) | ((laid & 0xffu) << 16u);
}

@compute @workgroup_size(64)
fn mix_steps(@builtin(local_invocation_index) lane: u32) {
  let first = mix_plan[MIX_HEAD_FIRST];
  let steps = mix_plan[MIX_HEAD_STEPS];
  let records = mix_plan[MIX_HEAD_RECORDS_AT];
  // Lane 0's alone: what the brush carries as the walk moves it.
  var carried = Carried(
    vec3<f32>(
      bitcast<f32>(mix_book[0]),
      bitcast<f32>(mix_book[1]),
      bitcast<f32>(mix_book[2]),
    ),
    bitcast<f32>(mix_book[MIX_BOOK_HELD]),
  );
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
      count += 1u;
      let tile = mix_tile(x, y);
      if (tile != MIX_NONE) {
        sum += vec4<f32>(mix_picture(mix_point(tile, x, y)));
      }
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
      // 🚨It lays what the brush carries FROM THE STEP BEFORE, and picks up
      // for the step after: Clip Studio's (`BrushGroundColorMixer`). The
      // stroke's first has none before it: it picks up what it lays.
      let pull = mix_float(at + MIX_STEP_PULL);
      let opens = first + step == 0u;
      if (opens) {
        carried = mix_picked(carried, mix_sums[0], mix_counts[0], pull);
      }
      let held = carried.held;
      // The drawing colour and what is carried, each by how much of it
      // there is.
      let drawing = mix_unpack(mix_plan[at + MIX_STEP_COLOUR]);
      let paint = mix_float(at + MIX_STEP_PAINT);
      let lent = (1.0 - paint) * held;
      let much = paint + lent;
      var deposit = drawing;
      if (much > 0.0) {
        deposit = (drawing * paint + carried.colour * lent) / much;
      }
      let density = mix_float(at + MIX_STEP_DENSITY);
      let thickness = density + (1.0 - density) * held;
      let alpha = mix_byte(f32(mix_plan[at + MIX_STEP_ALPHA]) * thickness);
      mix_book[MIX_BOOK_LOG + first + step] = alpha << 24u
        | mix_byte(deposit.x) << 16u
        | mix_byte(deposit.y) << 8u
        | mix_byte(deposit.z);
      if (!opens) {
        carried = mix_picked(carried, mix_sums[0], mix_counts[0], pull);
      }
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
    mix_book[0] = bitcast<u32>(carried.colour.x);
    mix_book[1] = bitcast<u32>(carried.colour.y);
    mix_book[2] = bitcast<u32>(carried.colour.z);
    mix_book[MIX_BOOK_HELD] = bitcast<u32>(carried.held);
  }
}
