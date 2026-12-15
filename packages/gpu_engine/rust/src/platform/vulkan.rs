//! What the platforms whose engine is a Vulkan device share — Android and
//! Linux.

use std::path::PathBuf;

use ash::vk;
use wgpu::hal::api::Vulkan;

/// A buffer of `desc` that the GPU alone reads and writes — no map, and no
/// use but a page's, a pool's or a stroke's — with device memory of its
/// own, apart from wgpu's allocator; none where the driver refuses it, or
/// `desc` asks another use.
///
/// 🔬WHY APART (F-627 — 검증/메인PC 2026-12-03 17:38, a Galaxy Tab S9,
/// build 1106, a heavy project played and its tab closed): wgpu's
/// allocator (gpu-allocator 0.28) takes the device's memory a block of 128
/// to 256 MiB at a time, hands out of the newest block first
/// (vulkan/mod.rs:547) and gives a block back only once nothing lies in it
/// (:667). The two pool pages left standing at the close — folded pages
/// 32 MiB, idle slots 32 MiB — lay in blocks the playing made, and held
/// them whole: 960 MiB taken and 66 handed out, where the blank project
/// had taken 192. A page apart takes its own bytes, and they go with it.
/// D3D12 makes its pages apart by the same seam (windows.rs), first for
/// the allocator's lock (card a-picture-lay-holds-the-raster-thread).
///
/// What wgpu would have done for it is none of a page's: no slot is read
/// before a store writes it (dab/landing.rs `placed`), so the bytes the
/// driver hands over are never seen. ⚠️A stroke's page is read first — a
/// pile adds to what its planes hold —, and the stroke zeroes it before
/// any pass runs over it (dab/stroke.rs `Stroke::zeroed`).
pub fn buffer_apart(device: &wgpu::Device, desc: &wgpu::BufferDescriptor) -> Option<wgpu::Buffer> {
    let usage = page_usage(desc.usage)?;
    // SAFETY: the raw device only makes a buffer and its memory, never
    // changes wgpu's own state.
    let hal_device = unsafe { device.as_hal::<Vulkan>() }?;
    let raw = hal_device.raw_device();
    let info = vk::BufferCreateInfo::default()
        .size(desc.size)
        .usage(usage)
        .sharing_mode(vk::SharingMode::EXCLUSIVE);
    // SAFETY: the info is a local that outlives the call.
    let buffer = unsafe { raw.create_buffer(&info, None) }.ok()?;
    let Some((memory, size)) = bound_memory(&hal_device, buffer) else {
        // SAFETY: the buffer is this call's alone, and nothing used it.
        unsafe { raw.destroy_buffer(buffer, None) };
        return None;
    };
    // SAFETY: the memory was made for this buffer, whole, and wgpu-hal
    // destroys both when wgpu lets the buffer go.
    let hal_buffer = unsafe { wgpu::hal::vulkan::Buffer::from_raw_managed(buffer, memory, 0, size) };
    // SAFETY: the buffer matches the descriptor, which asks no map.
    Some(unsafe { device.create_buffer_from_hal::<Vulkan>(hal_buffer, desc) })
}

/// The Vulkan uses of a buffer of `usage`, where it asks only what a pool
/// page does — bound by the passes, copied to and copied from.
fn page_usage(usage: wgpu::BufferUsages) -> Option<vk::BufferUsageFlags> {
    let page = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST;
    if !page.contains(usage) {
        return None;
    }
    let mut flags = vk::BufferUsageFlags::empty();
    for (asked, flag) in [
        (wgpu::BufferUsages::STORAGE, vk::BufferUsageFlags::STORAGE_BUFFER),
        (wgpu::BufferUsages::COPY_SRC, vk::BufferUsageFlags::TRANSFER_SRC),
        (wgpu::BufferUsages::COPY_DST, vk::BufferUsageFlags::TRANSFER_DST),
    ] {
        if usage.contains(asked) {
            flags |= flag;
        }
    }
    Some(flags)
}

/// Device memory made for `buffer`, whole, and bound to it — with its size
/// —, or none where the driver refuses.
fn bound_memory(hal_device: &wgpu::hal::vulkan::Device, buffer: vk::Buffer) -> Option<(vk::DeviceMemory, u64)> {
    let raw = hal_device.raw_device();
    // SAFETY: the buffer is live.
    let needs = unsafe { raw.get_buffer_memory_requirements(buffer) };
    let instance = hal_device.shared_instance().raw_instance();
    let kind = memory_type(instance, hal_device.raw_physical_device(), needs.memory_type_bits)?;
    let info = vk::MemoryAllocateInfo::default().allocation_size(needs.size).memory_type_index(kind);
    // SAFETY: the info is a local that outlives the call.
    let memory = unsafe { raw.allocate_memory(&info, None) }.ok()?;
    // SAFETY: the memory was made for this buffer's requirements, whole.
    if unsafe { raw.bind_buffer_memory(buffer, memory, 0) }.is_err() {
        // SAFETY: the memory is this call's alone, and bound to nothing.
        unsafe { raw.free_memory(memory, None) };
        return None;
    }
    Some((memory, needs.size))
}

/// The first of the device's memory types `allowed` holds that is the
/// device's own, or the first it holds at all.
pub(super) fn memory_type(instance: &ash::Instance, physical: vk::PhysicalDevice, allowed: u32) -> Option<u32> {
    // SAFETY: only reads the device's memory types.
    let memory = unsafe { instance.get_physical_device_memory_properties(physical) };
    let types = &memory.memory_types[..memory.memory_type_count as usize];
    let allowed = |index: usize| allowed & (1 << index) != 0;
    let local = |index: usize| types[index].property_flags.contains(vk::MemoryPropertyFlags::DEVICE_LOCAL);
    (0..types.len())
        .find(|&index| allowed(index) && local(index))
        .or_else(|| (0..types.len()).find(|&index| allowed(index)))
        .map(|index| index as u32)
}

/// What the driver makes of `device`'s pipelines kept in `folder`, or
/// nowhere where it is `None` (vendor/wgpu-hal, auxil/compile_cache.rs —
/// D3D12's by the same code).
pub fn keep_shaders(device: &wgpu::Device, folder: Option<PathBuf>) {
    // SAFETY: names only where the hal device keeps what it made.
    if let Some(hal_device) = unsafe { device.as_hal::<Vulkan>() } {
        hal_device.keep_shaders_in(folder);
    }
}

/// How many of `device`'s pipelines the folder it keeps them in has
/// answered ([`keep_shaders`]).
pub fn pipelines_found(device: &wgpu::Device) -> Option<u64> {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Vulkan>() }.map(|hal_device| hal_device.pipelines_found())
}

/// Lets go of each of `device`'s modules' naga IR once a pipeline is made
/// of it (vendor/wgpu-hal, auxil/let_go.rs — D3D12's and Metal's by the same code).
pub fn let_go_of_shader_ir(device: &wgpu::Device) {
    // SAFETY: only says what the hal device does after a pipeline.
    if let Some(hal_device) = unsafe { device.as_hal::<Vulkan>() } {
        hal_device.let_go_of_shader_ir(true);
    }
}

/// How many of `device`'s modules' IR was let go of
/// ([`let_go_of_shader_ir`]).
#[cfg(test)]
pub fn shader_ir_let_go(device: &wgpu::Device) -> Option<u64> {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Vulkan>() }.map(|hal_device| hal_device.shader_ir_let_go())
}

/// How many looks of `device`'s pipeline compiles found another's turn
/// held, and waited.
#[cfg(test)]
pub fn pipelines_waited(device: &wgpu::Device) -> u64 {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Vulkan>() }.map_or(0, |hal_device| hal_device.pipelines_waited())
}
