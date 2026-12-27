// The lines a square of fx Median counts along a way, [first, end), of a
// pixel at `at` reaching `reach` either side: of one on the paper, [low,
// high), the paper's alone.
fn median_span(at: i32, reach: i32, low: i32, high: i32) -> vec2<i32> {
  let whole = vec2<i32>(at - reach, at + reach + 1);
  let on = (at >= low) & (at < high);
  return select(whole, clamp(whole, vec2<i32>(low), vec2<i32>(high)), on);
}
