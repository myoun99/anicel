// The lens light's curve on the 16-bit scale run on cases a test hands in
// — the GPU half of lens_tests.rs's, appended to light.wgsl there: case i
// puts two words, the linear light of channel `channels[i]`
// (light_linear) and the channel of linear light `lights[i]`
// (light_unlinear).

@group(0) @binding(0) var<storage, read> channels: array<u32>;
@group(0) @binding(1) var<storage, read> lights: array<u32>;
@group(0) @binding(2) var<storage, read_write> results: array<u32>;

@compute @workgroup_size(64)
fn run_curve(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 2u + 1u >= arrayLength(&results)) {
    return;
  }
  results[i * 2u] = light_linear(channels[i]);
  results[i * 2u + 1u] = light_unlinear(lights[i]);
}
