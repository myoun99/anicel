// How bright a colour is, wherever the engine asks: Rec. 709's luma (ITU-R
// BT.709) by the app's own weights — 0.2126, 0.7152 and 0.0722
// (color_matrix.dart's `luminanceR` and its kin) as ten-thousandths,
// rounded half up — on the 16-bit scale or on bytes alike: a lens blur's
// light and its map's, a glow's, a track matte's, a threshold's, a luma
// key's, a channel taken from it. At most 10000 · 65535 + 5000: a u32.
// ↩️A track matte, a glow, a threshold, a luma key, a tint and a channel
// went by Rec. 601's, as After Effects was seen to weigh them: one law
// since 2026-12-26 (card effects-made-our-own-way).
// 📐THE APP'S WEIGHTS, NOT A NEARBY 2^16 (11-07, every byte triple against
// iris_gather.frag's ⌊dot(map, uChannel) · 255 + ½⌋ taken exactly):
// weights summing to 2^16 (13933 · 46871 · 4732) put 7,564 of the
// 16,777,216 map levels one off it, where a GPU running the app's float
// puts 192 to 253 — these put none.
fn luma(colour: vec3<u32>) -> u32 {
  return (luma_sum(colour) + 5000u) / 10000u;
}

// It ten thousand times over, exact.
fn luma_sum(colour: vec3<u32>) -> u32 {
  return 2126u * colour.x + 7152u * colour.y + 722u * colour.z;
}
