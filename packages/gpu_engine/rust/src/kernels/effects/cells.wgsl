// Cells over one straight pixel by where it lies: fx Cell Pattern. A lattice
// each of whose cells holds a point of its own, drawn any where in it, and
// what a pixel is told by how far off the nearest of those are (Worley, "A
// Cellular Texture Basis Function", SIGGRAPH 1996). In time each point goes on
// (wandered.wgsl).
//
// ⛔NO CELL IS DEFINED HERE — the app makes the words from the effect
// (`core/cell_noise.dart`, which has what each kind is and runs the same
// steps over the one pixel the eyedropper reads), and `effects::cells_words`
// holds them to what the sums here do. They are eleven, its host reading them
// through
//   fn law_word(at: u32) -> u32
// :
//   0…1  the moment's (perlin.wgsl's)
//   2    what a pixel is told, below
//   3    how far apart a point's places lie, 65536 to a cell
//   4    how many cells off a point is looked for: no nearest one lies
//        farther, nor one there is a border to
//   5…7  the tone's (toned.wgsl)
//   8    how many pixels a cell is wide, sixteen to one
//   9    the blend they are laid by, or by themselves (toned_over)
//   10   how much of them is laid, of 65535
// and its table, a lattice's thirteen (perlin.wgsl), through
//   fn table_word(at: u32) -> u32
//
// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE APP'S.
//
// Needs shared/wide.wgsl, shared/isqrt.wgsl, effects/drawn.wgsl,
// effects/perlin.wgsl, effects/wandered.wgsl and effects/toned.wgsl.

// A dome about each point, by how far off it is, squared.
const CELLS_BUBBLES: u32 = 0u;
// A pyramid about each, by the farther of its two sides.
const CELLS_CRYSTALS: u32 = 1u;
// A grey of its own for each, all the way to its border.
const CELLS_PLATES: u32 = 2u;
// How much farther the next one is.
const CELLS_PILLOW: u32 = 3u;
// (4) A tube along their borders, a quarter of a cell to either side.
//
// How far things lie is told in 8192ths of a cell.
const CELLS_PART: u32 = 8192u;
const CELLS_TUBE: u32 = 2048u;

fn perlin_word(at: u32) -> u32 {
  return law_word(at);
}

// Where the point of the cell `node` lies from its middle, 65536 to a cell.
fn cells_point(node: vec2<u32>) -> vec2<i32> {
  let at = wandered(node).one;
  let wide = law_word(3u);
  return vec2<i32>(perlin_shared(at.x, wide), perlin_shared(at.y, wide));
}

// Where a pixel lies: its cell, and how far past that one's corner.
struct CellsPlace {
  node: vec2<u32>,
  part: vec2<i32>,
}

// How far from there the point of the cell `off` it lies.
fn cells_way(place: CellsPlace, off: vec2<i32>) -> vec2<i32> {
  let middle = off * 65536 + 32768 - place.part;
  return (middle + cells_point(place.node + bitcast<vec2<u32>>(off)) + 4) >> vec2<u32>(3u);
}

fn cells_square(way: vec2<i32>) -> u32 {
  return bitcast<u32>(way.x * way.x + way.y * way.y);
}

// How far off, squared, as its kind has it.
fn cells_far(way: vec2<i32>) -> u32 {
  let side = max(abs(way.x), abs(way.y));
  return select(cells_square(way), bitcast<u32>(side * side), law_word(2u) == CELLS_CRYSTALS);
}

struct CellsNear {
  far: u32,
  way: vec2<i32>,
  node: vec2<u32>,
}

// How far the border between the nearest point and another lies: as far as
// half of what the one is farther than the other, over what they are apart.
fn cells_border(near: CellsNear, way: vec2<i32>, far: u32) -> u32 {
  let apart = isqrt_round(cells_square(way - near.way));
  return (far - near.far) / max(2u * apart, 1u);
}

// The grey that the cell `node` has of its own.
fn cells_own(node: vec2<u32>) -> u32 {
  return drawn_numbers(vec3<u32>(node, 0xffffffffu)).z >> 16u;
}

// How much of what is on this side of a border lies past it, a pixel wide,
// 1024 to as much: none where it is half a pixel off.
fn cells_past(border: u32) -> u32 {
  let part = 32768u - min((min(border, CELLS_PART) * law_word(8u)) >> 1u, 32768u);
  return (part << 10u) / (65536u - part);
}

// What lies beside the nearest point's cell: how far off its nearest border
// is, a tube's width at the most, and of plates the greys its pixel shows, by
// how much of each — so that where three meet each has a third of it.
struct CellsBeside {
  border: u32,
  greys: u32,
  shares: u32,
}

fn cells_beside(place: CellsPlace, near: CellsNear) -> CellsBeside {
  let reach = bitcast<i32>(law_word(4u));
  // None farther has its border so near: that lies as far as half of what the
  // one is farther, at the least.
  let past = isqrt_round(near.far) + 2u * CELLS_TUBE + 1u;
  let plates = law_word(2u) == CELLS_PLATES;
  var beside = CellsBeside(CELLS_TUBE, cells_own(near.node) << 10u, 1024u);
  for (var down = -reach; down <= reach; down = down + 1) {
    for (var across = -reach; across <= reach; across = across + 1) {
      let off = vec2<i32>(across, down);
      let way = cells_way(place, off);
      let far = cells_square(way);
      let border = cells_border(near, way, far);
      let other = any(way != near.way) & (far < past * past);
      beside.border = select(beside.border, min(beside.border, border), other);
      let share = select(0u, cells_past(border), plates & other);
      if (share > 0u) {
        beside.greys = beside.greys + cells_own(place.node + bitcast<vec2<u32>>(off)) * share;
        beside.shares = beside.shares + share;
      }
    }
  }
  return beside;
}

// How bright the cells at `at` are, 65536 to all there is.
fn cells_bright(at: vec2<i32>) -> i32 {
  let across_all = lattice_side(0u, at);
  let down_all = lattice_side(6u, at);
  let place = CellsPlace(
    vec2<u32>(across_all.y, down_all.y),
    vec2<i32>(i32(across_all.x >> 16u), i32(down_all.x >> 16u)),
  );
  let reach = bitcast<i32>(law_word(4u));
  var near = CellsNear(0xffffffffu, vec2<i32>(0), vec2<u32>(0u));
  var next = near;
  for (var down = -reach; down <= reach; down = down + 1) {
    for (var across = -reach; across <= reach; across = across + 1) {
      let off = vec2<i32>(across, down);
      let way = cells_way(place, off);
      let one = CellsNear(cells_far(way), way, place.node + bitcast<vec2<u32>>(off));
      if (one.far < near.far) {
        next = near;
        near = one;
      } else if (one.far < next.far) {
        next = one;
      }
    }
  }
  switch law_word(2u) {
    case CELLS_BUBBLES: {
      return 65536 - i32(min(near.far >> 10u, 65536u));
    }
    case CELLS_CRYSTALS: {
      return 65536 - i32(min(isqrt_round(near.far), CELLS_PART) * 8u);
    }
    case CELLS_PLATES: {
      let beside = cells_beside(place, near);
      return i32((beside.greys + (beside.shares >> 1u)) / beside.shares);
    }
    case CELLS_PILLOW: {
      return i32(min(isqrt_round(next.far) - isqrt_round(near.far), CELLS_PART) * 8u);
    }
    default: {
      let border = cells_beside(place, near).border;
      return 65536 - i32((border * border) >> 6u);
    }
  }
}

// One straight pixel at `at` with the cells over it.
fn cells_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let tone = Tone(law_word(5u), law_word(6u), law_word(7u));
  return toned_over(pixel, toned_grey(cells_bright(at) - 32768, tone), law_word(9u), law_word(10u));
}
