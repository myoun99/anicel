// How bright a colour is: Rec. 709's luma by the app's own weights —
// 0.2126, 0.7152 and 0.0722 (the light's lens_light.glsl `kLuma`, the map's
// shaded_passes.dart `luminance`) as ten-thousandths, rounded half up — on
// the 16-bit scale or on bytes alike: a lens blur's light (light.wgsl) and a
// blur map's where it reads one (gather.wgsl). At most 10000 · 65535 + 5000:
// a u32. ⛔Not a track matte's nor a glow's, which are as bright as After
// Effects reads them (`luma_601`).
// 📐THE APP'S WEIGHTS, NOT A NEARBY 2^16 (11-07, every byte triple against
// iris_gather.frag's ⌊dot(map, uChannel) · 255 + ½⌋ taken exactly):
// weights summing to 2^16 (13933 · 46871 · 4732) put 7,564 of the
// 16,777,216 map levels one off it, where a GPU running the app's float
// puts 192 to 253 — these put none.
fn luma(colour: vec3<u32>) -> u32 {
  return (2126u * colour.x + 7152u * colour.y + 722u * colour.z + 5000u) / 10000u;
}

// How bright a colour is to After Effects: Rec. 601's luma, 0.299, 0.587
// and 0.114 of its red, green and blue, rounded half up, on the 16-bit
// scale — a track matte's (composite.wgsl, and track_matte.dart's
// `matteLightOf`, which reads it the same) and a glow's in two colours
// (bright.wgsl), as AE's pure colours let that much through. At most
// 1000 · 65535 + 500: a u32.
fn luma_601(colour: vec3<u32>) -> u32 {
  return (299u * colour.x + 587u * colour.y + 114u * colour.z + 500u) / 1000u;
}
