// A circle for each colour, one within another: what gives a lamp's circle
// a rim of colour (lens.rs's `Lens::circles`). gather.wgsl's half that says
// which of the iris's table a channel reads, as circle.wgsl is where they
// all read one: the red its first, the green and the alpha its second, the
// blue its third.

// A level's shapes in the table — each circle's outline (0) and core (1),
// circle after circle —, and the words of its head.
const GATHER_SHAPES: u32 = 6u;
const GATHER_HEAD: u32 = 8u;

fn gather_covered(head: u32, k: u32) -> vec4<u32> {
  let middle = gather_table[head + 3u + k];
  return vec4<u32>(gather_table[head + 1u + k], middle, gather_table[head + 5u + k], middle);
}

// ⚡Each circle's row is read whole and the channels it has no part in let
// go, which a compiler leaves unread: a read is a channel's two words.
fn gather_add_row(sum: ptr<function, array<Wide, 4>>, level: u32, k: u32, row: u32, x: i32, row_y: i32) {
  let shape = level * GATHER_SHAPES + k;
  let first = gather_run(shape, row);
  let red = gather_row(x + first.x, x + first.y, row_y);
  let second = gather_run(shape + 2u, row);
  let green = gather_row(x + second.x, x + second.y, row_y);
  let third = gather_run(shape + 4u, row);
  let blue = gather_row(x + third.x, x + third.y, row_y);
  (*sum)[0] = wide_add((*sum)[0], red[0]);
  (*sum)[1] = wide_add((*sum)[1], green[1]);
  (*sum)[2] = wide_add((*sum)[2], blue[2]);
  (*sum)[3] = wide_add((*sum)[3], green[3]);
}
