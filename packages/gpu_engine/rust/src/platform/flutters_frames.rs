//! Flutter's own frames, as its GPU is through with each: what a screen asks
//! before it draws over a picture one of them reads.
//!
//! 🗣️관제 2026-12-23 (card a-fast-scrub-shows-pictures-of-frames-ahead): the
//! app hands a surface out again once Flutter has SUBMITTED the last of its
//! frames that shows it (the app's `ScreenTurns`), and the GPU may be behind:
//! under load a frame still to be drawn read what was drawn over it since, a
//! picture some frames ahead. ⛔Neither the app nor this engine's queue waits
//! for it: a surface that is read still is passed over for another.
//! 🔬Outside the app, one reader of D3D11 and one writer of D3D12, 60
//! overwrites: asked of none, 60 read wrong (an RTX 4080, 2026-12-22).
//!
//! Windows alone, where the Flutter that runs is Anicel's: patch 0015's fence
//! (egl/frames_fence.h) passes each frame's number.

use std::ffi::c_void;

use crate::device::Engine;

/// The fence as this engine's device has it open, and the handle it was
/// opened by: one handle to an engine's life, opened once.
///
/// ⚠️By a hold of D3D12's own device, not through wgpu's, as whether that is
/// gone is asked ([`super::asking_the_driver_of`]): a screen asks on the
/// thread the app's frames are built on, and wgpu's device is in no hand but
/// a thread's of the engine (`Engine::device`).
#[cfg(windows)]
pub(crate) struct FramesFence(std::sync::Mutex<Kept>);

#[cfg(windows)]
struct Kept {
    // ⚠️In this order: the fence is let go of first, into a library still
    // loaded.
    opened: Option<(isize, Option<windows::Win32::Graphics::Direct3D12::ID3D12Fence>)>,
    driver: Option<super::AskedAnywhere>,
}

#[cfg(windows)]
impl FramesFence {
    pub(crate) fn of(device: &wgpu::Device) -> Self {
        Self(std::sync::Mutex::new(Kept { opened: None, driver: super::AskedAnywhere::of(device) }))
    }

    /// How many of Flutter's frames the fence `handle` names has passed —
    /// none where it cannot be opened, tried once.
    fn passed(&self, handle: windows::Win32::Foundation::HANDLE) -> Option<u64> {
        let mut kept = self.0.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        if kept.opened.as_ref().is_none_or(|(by, _)| *by != handle.0 as isize) {
            let fence = kept.driver.as_ref().and_then(|driver| driver.fence_by(handle));
            kept.opened = Some((handle.0 as isize, fence));
        }
        let (_, fence) = kept.opened.as_ref()?;
        // SAFETY: a live fence's count is read.
        fence.as_ref().map(|fence| unsafe { fence.GetCompletedValue() })
    }
}

/// The number of the last of Flutter's frames its GPU is through with, by
/// `fence` — the NT handle of the fence that passes each frame's number
/// (patch 0015). Any thread asks, and none waits.
///
/// Every frame there is where the fence cannot be opened, or its device went:
/// a screen then draws by the app's frames alone, as on a stock Flutter.
///
/// # Safety
/// `engine` is live; `fence` is the handle of a fence, live as long as the
/// app draws.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_flutters_frame_through(engine: *const Engine, fence: *mut c_void) -> i64 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    #[cfg(windows)]
    {
        let passed = engine.flutters_frames.passed(windows::Win32::Foundation::HANDLE(fence));
        passed.and_then(|frame| i64::try_from(frame).ok()).unwrap_or(i64::MAX)
    }
    #[cfg(not(windows))]
    {
        let _ = (engine, fence);
        i64::MAX
    }
}

#[cfg(all(test, windows))]
mod tests {
    use windows::Win32::Foundation::{CloseHandle, GENERIC_ALL, HANDLE};
    use windows::Win32::Graphics::Direct3D12::{D3D12_FENCE_FLAG_SHARED, ID3D12Fence};
    use windows::core::PCWSTR;

    use super::*;
    use crate::device::gpu_engine_device_entered_here;
    use crate::testing::a_device_of_its_own;

    /// A fence as Flutter's stands to the engine: shared by its handle, and
    /// passed by whoever made it.
    struct Flutters {
        fence: ID3D12Fence,
        handle: HANDLE,
    }

    impl Flutters {
        fn on(engine: &Engine) -> Self {
            // SAFETY: the raw device makes a fence and a handle to it, and
            // nothing of wgpu's own state is changed.
            unsafe {
                let raw = engine.device().as_hal::<wgpu::hal::api::Dx12>().expect("a DX12 device");
                let raw = raw.raw_device();
                let fence: ID3D12Fence = raw.CreateFence(0, D3D12_FENCE_FLAG_SHARED).expect("a fence");
                let handle = raw.CreateSharedHandle(&fence, None, GENERIC_ALL.0, PCWSTR::null()).expect("its handle");
                Self { fence, handle }
            }
        }

        fn drew(&self, frame: u64) {
            // SAFETY: the fence is live.
            unsafe { self.fence.Signal(frame) }.expect("signalled");
        }

        fn through(&self, engine: &Engine) -> i64 {
            // SAFETY: the engine and the handle are live.
            unsafe { gpu_engine_flutters_frame_through(engine, self.handle.0) }
        }
    }

    impl Drop for Flutters {
        fn drop(&mut self) {
            // SAFETY: the handle came from CreateSharedHandle, closed once.
            let _ = unsafe { CloseHandle(self.handle) };
        }
    }

    #[test]
    fn the_frame_flutters_gpu_is_through_with_is_said_as_its_fence_passes_it() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (first, anew) = (Flutters::on(&engine), Flutters::on(&engine));
        let entered = gpu_engine_device_entered_here();
        assert_eq!(first.through(&engine), 0);
        first.drew(6);
        assert_eq!(first.through(&engine), 6);
        first.drew(7);
        assert_eq!(first.through(&engine), 7);
        anew.drew(1);
        assert_eq!(anew.through(&engine), 1, "the fence asked by now, not the one opened first");
        assert_eq!(gpu_engine_device_entered_here(), entered, "the engine's device in no hand of who asks");
    }

    #[test]
    fn a_fence_that_cannot_be_opened_holds_no_surface() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        // SAFETY: the engine is live, and no handle is what is refused.
        let said = unsafe { gpu_engine_flutters_frame_through(&engine, std::ptr::null_mut()) };
        assert_eq!(said, i64::MAX);
    }
}
