// Which two of the six a screen is told by — red, yellow, green, cyan, blue
// and magenta, each as strong as it has it — a colour lies between, round
// OKLab's greys (oklab.wgsl): what fx Black & White and Selective Color go
// by. The app's is `core/six_hues.dart`.
//
// Between two of them a colour is so much of the one and so much of the
// other, both by how red and how yellow it is alone: two numbers a sixth
// make of those whatever goes by how much of each it is (SixHues.between).

// Where the six lie, how red and how yellow, 2^14 at one.
const SIXTHS_RED: vec2<i32> = vec2<i32>(3684, 2062);
const SIXTHS_YELLOW: vec2<i32> = vec2<i32>(-1169, 3253);
const SIXTHS_GREEN: vec2<i32> = vec2<i32>(-3832, 2941);
const SIXTHS_CYAN: vec2<i32> = vec2<i32>(-2448, -645);
const SIXTHS_BLUE: vec2<i32> = vec2<i32>(-532, -5104);
const SIXTHS_MAGENTA: vec2<i32> = vec2<i32>(4498, -2771);

// Whether what lies at `at` is on round from the `corner`, no more than half
// the way.
fn sixth_past(corner: vec2<i32>, at: vec2<i32>) -> bool {
  return corner.x * at.y - corner.y * at.x >= 0;
}

// Which of the six it lies past, the next not.
fn sixth_of(at: vec2<i32>) -> u32 {
  let red = sixth_past(SIXTHS_RED, at);
  let yellow = sixth_past(SIXTHS_YELLOW, at);
  let green = sixth_past(SIXTHS_GREEN, at);
  let cyan = sixth_past(SIXTHS_CYAN, at);
  let blue = sixth_past(SIXTHS_BLUE, at);
  let magenta = sixth_past(SIXTHS_MAGENTA, at);
  var sixth = 5u;
  sixth = select(sixth, 4u, blue & !magenta);
  sixth = select(sixth, 3u, cyan & !blue);
  sixth = select(sixth, 2u, green & !cyan);
  sixth = select(sixth, 1u, yellow & !green);
  return select(sixth, 0u, red & !yellow);
}
