// OKLab, a colour as the eye tells it from another — Björn Ottosson's ("A
// perceptual color space for image processing", 2020; CSS Color 4 §9.3) —,
// for the laws of one pixel that choose or move a colour: how light it is,
// and how green to red and how blue to yellow. How far two lie apart is how
// unlike they look, a turn round the grey axis is a hue's alone, and a grey
// is a grey. Needs linear.wgsl and shared/isqrt.wgsl.
//
// In integers, so every device gives the same number: each of the three is
// 2^18 at one, a matrix's figures 2^16 at one, each row's together what the
// row's are — 1, or of the two a grey has none of 0. The app runs the same
// steps over the one pixel the eyedropper reads (`core/oklab.dart`), and
// makes the table: sRGB's light (linear.wgsl), then from the 257th word on a
// cube's, whose way back is the cube root.

// Where the cubes begin in the table.
const OKLAB_CUBES: u32 = 257u;

// White's lightness.
const OKLAB_ONE: i32 = 0x40000;

// All the light there is.
const OKLAB_WHITE: i32 = 0x1000000;

// `value`, under 2^28 either way, by a figure of the matrices.
fn oklab_part(value: i32, figure: i32) -> i32 {
  let part = i32(light_part(u32(abs(value)), u32(abs(figure))));
  return select(part, -part, (value < 0) != (figure < 0));
}

fn oklab_row(three: vec3<i32>, figures: vec3<i32>) -> i32 {
  return oklab_part(three.x, figures.x) + oklab_part(three.y, figures.y) + oklab_part(three.z, figures.z);
}

// As much of `light`, under 2^26, as `cone` of 2^18 is, one under 2^19 —
// the high bits and the low twelve apart, each product below 2^32.
fn oklab_of_cone(light: u32, cone: u32) -> u32 {
  return ((light >> 12u) * cone + (((light & 0xfffu) * cone) >> 12u) + 32u) >> 6u;
}

// A cone's light, its cube, of what it answers with — no more than one and a
// half either way, past which no colour's lies.
fn oklab_cube(cone: i32) -> i32 {
  let far = min(u32(abs(cone)), 0x60000u);
  let cube = i32(oklab_of_cone(oklab_of_cone(far << 6u, far), far));
  return select(cube, -cube, cone < 0);
}

// What a cone answers `light` with, its cube root: where the table's line
// has it, and that put right by how far its cube is out.
fn oklab_root(light: i32) -> i32 {
  let place = curve_place(OKLAB_CUBES, u32(light));
  let low = table_word(OKLAB_CUBES + place);
  let gap = table_word(OKLAB_CUBES + place + 1u) - low;
  let on = i32((place << 10u) + (((u32(light) - low) << 10u) + (gap >> 1u)) / gap);
  let out = oklab_cube(on) - light;
  let by = i32(((u32(abs(out)) << 10u) + (gap >> 1u)) / gap);
  return on - select(by, -by, out < 0);
}

// Where the straight colour c, 65535 at one, lies.
fn oklab_of(c: vec3<u32>) -> vec3<i32> {
  let light = vec3<i32>(vec3<u32>(light_of(c.x), light_of(c.y), light_of(c.z)));
  let cones = vec3<i32>(
    oklab_root(oklab_row(light, vec3<i32>(27015, 35149, 3372))),
    oklab_root(oklab_row(light, vec3<i32>(13887, 44610, 7039))),
    oklab_root(oklab_row(light, vec3<i32>(5787, 18463, 41286))),
  );
  return vec3<i32>(
    oklab_row(cones, vec3<i32>(13792, 52011, -267)),
    oklab_row(cones, vec3<i32>(129630, -159160, 29530)),
    oklab_row(cones, vec3<i32>(1698, 51300, -52998)),
  );
}

// How far apart two lie, so far one way and the other.
fn oklab_apart(by: vec2<i32>) -> u32 {
  return isqrt_round(u32(by.x * by.x) + u32(by.y * by.y));
}

// How strong the colour that lies at `lab` is, 2^18 at one: how far from the
// greys, taken of the halves, whose squares together are below 2^32 of any
// colour's.
fn oklab_chroma(lab: vec3<i32>) -> u32 {
  return 2u * oklab_apart(lab.yz >> vec2<u32>(1u));
}

// The red, green and blue light of a colour as light as `lab_light`, its
// cones as far from a grey's as `keeps` of 1024 of `apart`.
fn oklab_light(lab_light: i32, apart: vec3<i32>, keeps: i32) -> vec3<i32> {
  let on = vec3<i32>(lab_light) + ((apart * keeps) >> vec3<u32>(10u));
  let cones = vec3<i32>(oklab_cube(on.x), oklab_cube(on.y), oklab_cube(on.z));
  return vec3<i32>(
    oklab_row(cones, vec3<i32>(267173, -216774, 15137)),
    oklab_row(cones, vec3<i32>(-83128, 171033, -22369)),
    oklab_row(cones, vec3<i32>(-275, -46099, 111910)),
  );
}

// Whether a screen has it, by what the sums above may be out.
fn oklab_is_shown(light: vec3<i32>) -> bool {
  return all(clamp(light, vec3<i32>(-0x800), vec3<i32>(OKLAB_WHITE + 0x800)) == light);
}

// The straight colour that lies at `lab` — and where a screen has none
// there the strongest it has as light, of that hue: CSS Color 4 §13.2 brings
// a colour into its gamut so, halving the way.
fn oklab_colour(lab: vec3<i32>) -> vec3<u32> {
  let apart = vec3<i32>(
    oklab_part(lab.y, 25974) + oklab_part(lab.z, 14143),
    -oklab_part(lab.y, 6918) - oklab_part(lab.z, 4185),
    -oklab_part(lab.y, 5864) - oklab_part(lab.z, 84639),
  );
  var light = oklab_light(lab.x, apart, 1024);
  if (!oklab_is_shown(light)) {
    var keeps = 0;
    for (var step = 512; step > 0; step >>= 1u) {
      let more = keeps + step;
      keeps = select(keeps, more, oklab_is_shown(oklab_light(lab.x, apart, more)));
    }
    light = oklab_light(lab.x, apart, keeps);
  }
  let shown = vec3<u32>(max(light, vec3<i32>(0)));
  return vec3<u32>(light_value(shown.x), light_value(shown.y), light_value(shown.z));
}
