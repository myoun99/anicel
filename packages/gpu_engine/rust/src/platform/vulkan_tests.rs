//! What a Vulkan device makes of a pipeline its driver would not make
//! (vendor/wgpu-hal, vulkan/mod.rs `map_pipeline_err`): that pipeline
//! refused, the device standing — as D3D12's is. Board
//! fx-plugin-sdk-publish (검증/메인PC 2026-12-17): a plugin the Galaxy Tab's
//! Adreno could not compile took its device down, and with it the canvas.

use ash::vk;
use wgpu::hal::vulkan::{map_pipeline_err, stages_named};
use wgpu::hal::{DeviceError, PipelineError};

#[test]
fn a_pipeline_the_driver_would_not_make_is_refused_not_the_device_lost() {
    for refused in [
        vk::Result::ERROR_UNKNOWN,
        vk::Result::ERROR_INITIALIZATION_FAILED,
        vk::Result::ERROR_OUT_OF_HOST_MEMORY,
        vk::Result::ERROR_OUT_OF_DEVICE_MEMORY,
        vk::Result::ERROR_INVALID_SHADER_NV,
    ] {
        let mapped = map_pipeline_err(refused, wgpu::ShaderStages::COMPUTE);
        assert!(
            matches!(
                mapped,
                PipelineError::Linkage(wgpu::ShaderStages::COMPUTE, ref why)
                    if why.contains(&refused.to_string())
            ),
            "{refused:?}: {mapped:?}"
        );
    }
}

#[test]
fn a_driver_that_lost_the_device_says_so() {
    let mapped = map_pipeline_err(vk::Result::ERROR_DEVICE_LOST, wgpu::ShaderStages::COMPUTE);
    assert!(matches!(mapped, PipelineError::Device(DeviceError::Lost)), "{mapped:?}");
}

#[test]
fn a_refused_pipeline_names_the_stages_it_was_made_of() {
    let stage = |flags| vk::PipelineShaderStageCreateInfo::default().stage(flags);
    assert_eq!(
        stages_named(&[stage(vk::ShaderStageFlags::VERTEX), stage(vk::ShaderStageFlags::FRAGMENT)]),
        wgpu::ShaderStages::VERTEX_FRAGMENT
    );
    assert_eq!(stages_named(&[stage(vk::ShaderStageFlags::MESH_EXT)]), wgpu::ShaderStages::MESH);
}
