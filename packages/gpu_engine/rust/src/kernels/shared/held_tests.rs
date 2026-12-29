//! What an encoder's bodies compute goes in one pass where nothing lies
//! between ([`super::dispatch::Held`]), and in turn where something does.

use super::dispatch::PASSES;
use super::{Copied, Encoded, copied, pipeline, whole};
use crate::device::{Encoding, Engine, storage_texture};
use crate::testing::{a_device_of_its_own, read_buffer};

/// Adds the word put on `words` to the one `onto` holds, ten times that.
const ADDS: &str = "
@group(0) @binding(0) var<storage, read> words: array<u32>;
@group(0) @binding(1) var<storage, read_write> onto: array<u32>;
@compute @workgroup_size(1) fn adds() { onto[0] = onto[0] * 10u + words[0]; }";

/// Paints a texture through a binding only written by, in the colour put on
/// `words`.
const PAINTS: &str = "
@group(0) @binding(0) var<storage, read> words: array<u32>;
@group(0) @binding(1) var onto: texture_storage_2d<rgba8unorm, write>;
@compute @workgroup_size(8, 8) fn paints(@builtin(global_invocation_id) at: vec3<u32>) {
    textureStore(onto, at.xy, unpack4x8unorm(words[0]));
}";

fn made(engine: &Engine) -> wgpu::Buffer {
    let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST;
    engine.device().create_buffer(&wgpu::BufferDescriptor { label: Some("held"), size: 4, usage, mapped_at_creation: false })
}

fn word(engine: &Engine, buffer: &wgpu::Buffer) -> u32 {
    u32::from_le_bytes(read_buffer(engine, buffer)[..4].try_into().expect("a word"))
}

/// The passes `encodes` goes in, on an encoder of its own.
fn passes(engine: &Engine, encodes: impl FnOnce(&mut Encoding)) -> u64 {
    let before = PASSES.get();
    let mut encoding = Encoding::new(engine);
    encodes(&mut encoding);
    drop(encoding);
    PASSES.get() - before
}

#[test]
fn dispatches_with_nothing_but_words_of_their_own_between_go_in_one_pass_in_order() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let adds = pipeline(engine, &[ADDS], "adds");
    let (own, onto) = ([made(engine), made(engine), made(engine)], made(engine));
    let went = passes(engine, |encoding| {
        for (words, said) in own.iter().zip(1u32..) {
            encoding.puts(words, 0, &said.to_le_bytes());
            encoding.computes(&[Encoded { pipeline: &adds, bound: whole(&[(0, words), (1, &onto)]), groups: (1, 1, 1) }]);
        }
    });
    assert_eq!((went, word(engine, &onto)), (1, 123));
}

// The words of the second would else go ahead of the first, which reads them.
#[test]
fn words_put_where_a_dispatch_before_them_reads_or_writes_go_behind_it() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let adds = pipeline(engine, &[ADDS], "adds");
    let (words, onto) = (made(engine), made(engine));
    let one = || Encoded { pipeline: &adds, bound: whole(&[(0, &words), (1, &onto)]), groups: (1, 1, 1) };
    let went = passes(engine, |encoding| {
        for said in 1u32..4 {
            encoding.puts(&words, 0, &said.to_le_bytes());
            encoding.computes(&[one()]);
        }
    });
    assert_eq!((went, word(engine, &onto)), (3, 123), "read");
    let went = passes(engine, |encoding| {
        encoding.computes(&[one()]);
        encoding.puts(&onto, 0, &7u32.to_le_bytes());
        encoding.computes(&[one()]);
    });
    assert_eq!((went, word(engine, &onto)), (2, 73), "written");
}

#[test]
fn what_is_no_dispatch_goes_behind_the_ones_before_it() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let adds = pipeline(engine, &[ADDS], "adds");
    let (words, onto, copy) = (made(engine), made(engine), made(engine));
    let one = || Encoded { pipeline: &adds, bound: whole(&[(0, &words), (1, &onto)]), groups: (1, 1, 1) };
    let went = passes(engine, |encoding| {
        encoding.puts(&words, 0, &4u32.to_le_bytes());
        encoding.computes(&[one()]);
        copied(encoding.encoder(), [Copied { from: (&onto, 0), into: (&copy, 0), bytes: 4 }]);
        encoding.computes(&[one()]);
    });
    assert_eq!((went, word(engine, &copy), word(engine, &onto)), (2, 4, 44));
}

// Nothing orders two write-only uses of a texture in a pass
// (`land_storage_writes`' 🚨): they go in two, as before.
#[test]
fn dispatches_onto_one_texture_go_in_a_pass_each() {
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let paints = pipeline(engine, &[PAINTS], "paints");
    let texture = || storage_texture(&engine.device(), 8, 8, wgpu::TextureFormat::Rgba8Unorm);
    let (one, other, words) = (texture(), texture(), made(engine));
    let onto = |texture: &wgpu::Texture| texture.create_view(&wgpu::TextureViewDescriptor::default());
    let painted = |textures: [&wgpu::Texture; 2]| {
        let views = textures.map(onto);
        passes(engine, |encoding| {
            for view in &views {
                let mut bound = whole(&[(0, &words)]);
                bound.push(wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(view) });
                encoding.computes(&[Encoded { pipeline: &paints, bound, groups: (1, 1, 1) }]);
            }
        })
    };
    assert_eq!(painted([&one, &other]), 1, "LIVENESS: one each");
    assert_eq!(painted([&one, &one]), 2);
}
