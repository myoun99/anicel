//! A platform with no bridge to Flutter's screen yet: the engine finds no
//! adapter there and makes no surface.

use std::ffi::c_void;

pub const BACKENDS: wgpu::Backends = wgpu::Backends::empty();

/// No device opens here, so nothing is compiled to keep.
pub fn keep_shaders(_device: &wgpu::Device, _folder: Option<std::path::PathBuf>) {}

/// No device opens here.
pub fn let_go_of_shader_ir(_device: &wgpu::Device) {}

#[cfg(test)]
pub fn shader_ir_let_go(_device: &wgpu::Device) -> Option<u64> {
    None
}

pub fn pipelines_found(_device: &wgpu::Device) -> Option<u64> {
    None
}

/// No device opens here: wgpu's own, as any.
pub fn buffer_apart(device: &wgpu::Device, desc: &wgpu::BufferDescriptor) -> Option<wgpu::Buffer> {
    super::buffer_by_wgpu(device, desc)
}

pub struct SharedHandle;

impl SharedHandle {
    pub fn raw(&self) -> *mut c_void {
        std::ptr::null_mut()
    }

    /// What Flutter shows, where it is not the texture the kernels write
    /// — never here.
    pub fn shown(&self) -> Option<&wgpu::Texture> {
        None
    }

    /// How the buffer was laid out, read back off it — where the platform
    /// lets the engine say ([`super::Laid`]): never here.
    pub fn laid_said(&self) -> String {
        String::new()
    }
}

pub fn create(
    _device: &wgpu::Device,
    _width: u32,
    _height: u32,
    _format: wgpu::TextureFormat,
    _laid: super::Laid,
) -> Result<(wgpu::Texture, SharedHandle), String> {
    Err("no bridge to Flutter's screen on this platform yet".into())
}

/// The way a surface reaches Flutter's screen here, for the debug screen.
pub fn screen_said(_device: &wgpu::Device) -> String {
    "none".to_owned()
}

pub fn adapter_luid(_adapter: &wgpu::Adapter) -> Option<u64> {
    None
}

/// No adapter is named by LUID here ([`adapter_luid`]), so none is the one
/// a LUID names.
pub fn adapter_of(_instance: &wgpu::Instance, _luid: u64) -> Option<wgpu::Adapter> {
    None
}

/// No heap of views is made whole here — D3D12's device alone makes
/// one (device.rs `VIEWS`).
pub fn views_held(_device: &wgpu::Device) -> Option<(u64, u64)> {
    None
}

pub fn video_memory(_adapter: &wgpu::Adapter) -> Option<super::VideoMemory> {
    None
}

/// Why the device went — unsaid: there is none here to go.
pub fn device_went_by(_device: &wgpu::Device) -> u32 {
    super::WENT_UNSAID
}

/// What asks the device's driver whether it took the device — nothing:
/// there is no device here to take.
pub fn asking_the_driver_of(_device: &wgpu::Device) -> Option<super::DriverAsked> {
    None
}
