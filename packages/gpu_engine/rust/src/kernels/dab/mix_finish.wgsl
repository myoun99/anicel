// A mixing brush's picture landed on the cel (card a-mixing-brush-mixes-as-
// clip-studio-does): each pixel its dabs laid anything on, its ink taken
// apart from the cel and laid on that once — in the stroke's mode, as high
// as its dabs stand there under its paper and its second tip, under the
// cover (blur_cel.wgsl).
//
// A dab moves the picture toward its colour as thick as that is by what it
// lays, so where the dabs have laid `laid` in all the picture is
// cel · (1 − laid) + ink · laid. The ink is that, and how high it lies the
// landing's to say: an opacity, a paper over the whole stroke and a second
// tip's view scale it once, as they do a stroke that lies over the cel.
//
// Needs blur_cel.wgsl and the stroke's view on its pages (`view`) before it:
// what its dabs have laid at a pixel, and how high it shows, 16 bits each,
// the first lower (pile.wgsl).

const BLUR_COVER_MODE: u32 = 8u;

// A channel of the ink that lies `laid` high in `own`, over the cel's.
fn mix_ink_of(cel: u32, own: u32, laid: u32) -> u32 {
  let apart = blend_div(min(max(cel, own) - min(cel, own), laid), laid);
  return select(cel - min(apart, cel), min(cel + apart, W_ONE), own >= cel);
}

@compute @workgroup_size(256)
fn mix_finish(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let k = blur_cel_tile(group, 0u);
  let at = blur_cel_plane(group, lane);
  let view = view_word(k, at / 2u);
  let laid = view & 0xffffu;
  if (laid == 0u) {
    return;
  }
  let own = blend_unpack16(vec2<u32>(page_word(k, at), page_word(k, at + 1u)));
  let word = blur_cel_word(group, lane);
  let stored = blur_cel[word];
  let cel = blend_unpack8_premultiplied(stored);
  let thick = mix_ink_of(cel.w, own.w, laid);
  let ink = min(
    vec3<u32>(
      mix_ink_of(cel.x, own.x, laid),
      mix_ink_of(cel.y, own.y, laid),
      mix_ink_of(cel.z, own.z, laid),
    ),
    vec3<u32>(thick),
  );
  let high = blend_mul(view >> 16u, blur_cel_cover(group, lane));
  let mode = blur_given[BLUR_COVER_MODE];
  if (mode == BLEND_NORMAL) {
    blur_cel[word] = blend_pack8_premultiplied(blend_toward4(cel, vec4<u32>(ink, thick), high));
    return;
  }
  if (thick == 0u) {
    return;
  }
  let colour = vec3<u32>(blend_div(ink.x, thick), blend_div(ink.y, thick), blend_div(ink.z, thick));
  blur_cel[word] = blend_pack8(
    blend_composite(mode, vec4<u32>(colour, blend_mul(thick, high)), blend_unpack8(stored)),
  );
}
