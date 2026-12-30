//! A frame made of a shot (gpu-export-path ①⑵): what a surface shows, laid
//! over the frame's ground — the frame the lay makes of the same picture on
//! a frame of that ground, whichever way the surface lies.

use super::tests::{frame, premultiplied, put_in, rig};
use super::{Cover, Picture, Shot, Shown};
use crate::device::Engine;
use crate::kernels::shared::room;
use crate::platform::{stores, surface_format};
use crate::testing::last_error;

/// 101 x 21 — past one group of 64 across, and no whole number of them —, in
/// a surface three texels wider and taller.
const PICTURE: Picture = Picture { width: 101, height: 21 };

/// What a surface holds past the picture: no pixel of these pictures.
const PAST: u32 = 0xff12_3456;

const WHITE: u32 = 0xffff_ffff;

/// Whether a surface lies BGRA, each way one can on `engine`'s device:
/// Android's stores to no such texture ([`stores`]), and the app asks for
/// none there. ↩️These tests asked for one on every device till 2026-12-30,
/// and the Galaxy Tab ran none that did.
pub(super) fn ways(engine: &Engine) -> impl Iterator<Item = bool> + use<> {
    let stored = [false, true].map(|bgra| stores(engine, surface_format(bgra)).then_some(bgra));
    stored.into_iter().flatten()
}

/// A surface three texels wider and taller than `picture`, laid RGBA or
/// `bgra`, holding `pixel` — a premultiplied word, red the low byte — and
/// [`PAST`] beyond the picture.
pub(super) fn surface(engine: &Engine, picture: Picture, bgra: bool, pixel: impl Fn(u32, u32) -> u32) -> wgpu::Texture {
    let (width, height) = (picture.width + 3, picture.height + 3);
    let texture = crate::device::storage_texture(&engine.device(), width, height, surface_format(bgra));
    let bytes: Vec<u8> = (0..texture.height())
        .flat_map(|y| (0..texture.width()).map(move |x| (x, y)))
        .flat_map(|(x, y)| {
            let word = if x < picture.width && y < picture.height { pixel(x, y) } else { PAST };
            let [r, g, b, a] = word.to_le_bytes();
            if bgra { [b, g, r, a] } else { [r, g, b, a] }
        })
        .collect();
    let layout = wgpu::TexelCopyBufferLayout {
        offset: 0,
        bytes_per_row: Some(texture.width() * 4),
        rows_per_image: Some(texture.height()),
    };
    engine.queue.write_texture(texture.as_image_copy(), &bytes, layout, texture.size());
    texture
}

/// `picture` of `pixel` laid over a frame of `ground` by the lay, as `cut`
/// says.
fn laid(ground: u32, pixel: impl Fn(u32, u32) -> u32, cover: Option<&Cover>, within: Option<[i32; 4]>) -> Vec<u8> {
    let rig = rig();
    let picture = frame(PICTURE.width, PICTURE.height, pixel);
    let laid = rig.ground(PICTURE, ground);
    rig.lay.run(rig.engine, &laid, (&picture, (0, 0)), u16::MAX, cover, within).expect("laid");
    bytes(&laid)
}

fn bytes(frame: &Shown) -> Vec<u8> {
    put_in(rig().engine, &frame.rows, PICTURE.rgba_bytes())
}

/// A cover of [`PICTURE`]'s size, a byte of its own a pixel.
fn cover() -> Cover {
    let alpha: Vec<u8> = (0..PICTURE.width * PICTURE.height).map(|at| (at * 37 % 256) as u8).collect();
    Cover::of(rig().engine, &alpha, PICTURE).expect("cover")
}

// Every way a surface lies, over a clear ground, a white one and one half
// there.
#[test]
fn a_shot_is_its_picture_laid_over_its_ground() {
    let (engine, shot) = (rig().engine, Shot::new());
    for ground in [0, WHITE, 0x8040_80ff] {
        let want = laid(ground, premultiplied(5), None, None);
        for bgra in ways(engine) {
            let surface = surface(engine, PICTURE, bgra, premultiplied(5));
            let frame = shot.run(engine, &surface, PICTURE, ground, (None, None)).expect("a shot");
            assert!(bytes(&frame) == want, "over {ground:x}, bgra {bgra}");
        }
    }
}

// Any ground lies under it premultiplied, as it lies in a frame laid with
// it: every alpha there is, its colours whole, none and between.
#[test]
fn a_shot_of_nothing_is_its_ground() {
    let (engine, shot) = (rig().engine, Shot::new());
    let clear = surface(engine, PICTURE, false, |_, _| 0);
    for alpha in 0..=255u32 {
        let ground = alpha << 24 | (alpha * 7 % 256) << 16 | 0xff00 | alpha * 89 % 256;
        let frame = shot.run(engine, &clear, PICTURE, ground, (None, None)).expect("a shot");
        assert!(bytes(&frame) == bytes(&rig().ground(PICTURE, ground)), "ground {ground:x}");
    }
}

// Cut by a cover and by the pixels named — past the frame at one side, at
// all of them, or none —: what is cut away leaves the ground.
#[test]
fn a_shot_is_cut_as_a_lay_is() {
    let (engine, shot, cover) = (rig().engine, Shot::new(), cover());
    let surface = surface(engine, PICTURE, false, premultiplied(6));
    for cut in [
        (Some(&cover), None),
        (None, Some([5, 2, 33, 19])),
        (Some(&cover), Some([-4, 3, 190, 20])),
        (None, Some([7, 7, 7, 9])),
        (None, Some([-9, -9, -3, -2])),
        (None, Some([0, 0, i32::MAX, 11])),
    ] {
        let want = laid(WHITE, premultiplied(6), cut.0, cut.1);
        let frame = shot.run(engine, &surface, PICTURE, WHITE, cut).expect("a shot");
        assert!(bytes(&frame) == want, "within {:?}", cut.1);
    }
}

// A binding of three of its rows makes it three rows a pass, each band's
// frame and cover bound from where the device lets a binding begin.
#[test]
fn a_shot_past_a_binding_is_made_a_band_of_rows_at_a_time() {
    let (engine, shot, cover) = (rig().engine, Shot::new(), cover());
    let step = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
    let surface = surface(engine, PICTURE, false, premultiplied(7));
    let made = |room: u64| {
        let cut = (Some(&cover), Some([1, 1, 100, 20]));
        bytes(&shot.made_by(engine, (&surface, PICTURE), WHITE, cut, room).expect("a shot"))
    };

    assert!(made(step + 3 * 4 * u64::from(PICTURE.width)) == made(room(engine)));
}

#[test]
fn a_shot_that_is_none_is_refused() {
    let (engine, shot, cover) = (rig().engine, Shot::new(), cover());
    let own = surface(engine, PICTURE, false, |_, _| WHITE);
    let refused = |texture: &wgpu::Texture, picture: Picture, cover: Option<&Cover>| {
        assert!(shot.run(engine, texture, picture, 0, (cover, None)).is_none());
        last_error()
    };

    assert_eq!(refused(&own, Picture { width: 0, height: 2 }, None), "a picture is not empty, not 0x2");
    assert_eq!(refused(&own, Picture { width: 105, height: 2 }, None), "a 105x2 picture is not in a 104x24 surface");
    assert_eq!(refused(&own, Picture { width: 4, height: 25 }, None), "a 4x25 picture is not in a 104x24 surface");
    let small = Picture { width: 4, height: 4 };
    assert_eq!(refused(&own, small, Some(&cover)), "a 101x21 cover is not a 4x4 frame's");
    let other = crate::device::storage_texture(&engine.device(), 4, 4, wgpu::TextureFormat::Rgba16Float);
    assert_eq!(refused(&other, small, None), "a frame shown is 8-bit RGBA or BGRA, not Rgba16Float");
    let screen = engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("test screen"),
        size: wgpu::Extent3d { width: 4, height: 4, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: crate::platform::SURFACE_USES,
        view_formats: &[],
    });
    assert_eq!(refused(&screen, small, None), "a frame is made of a shot's surface, not of a screen's");
}
