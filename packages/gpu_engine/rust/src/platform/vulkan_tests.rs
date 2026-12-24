//! What a Vulkan driver is asked of a pipeline, and what a device makes of
//! one its driver would not make
//! (vendor/wgpu-hal, vulkan/mod.rs `map_pipeline_err`): that pipeline
//! refused, the device standing — as D3D12's is. Board
//! fx-plugin-sdk-publish (검증/메인PC 2026-12-17): a plugin the Galaxy Tab's
//! Adreno could not compile took its device down, and with it the canvas.

use ash::vk;
use wgpu::hal::vulkan::{DriverSaid, map_pipeline_err, stages_named};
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

// Board the-app-was-never-seen-on-a-mali-gpu: a driver that writes a
// stage's word whatever the count it is told writes it somewhere.
#[test]
fn a_driver_is_handed_a_place_for_the_stage_s_word_as_for_the_pipeline_s() {
    let mut said = DriverSaid::default();
    let asked = said.asked();
    let (pipeline, stages) = (asked.p_pipeline_creation_feedback, asked.p_pipeline_stage_creation_feedbacks);
    assert_eq!(asked.pipeline_stage_creation_feedback_count, 1, "a compute pipeline's one stage");
    assert!(!pipeline.is_null() && !stages.is_null());
    assert_ne!(pipeline, stages);
}

#[test]
fn a_driver_of_vulkan_1_3_is_asked_what_it_took_but_not_arm_s() {
    let asked = |vendor_id, version| {
        DriverSaid::is_asked_of(&vk::PhysicalDeviceProperties { vendor_id, ..Default::default() }, version)
    };
    const ARM: u32 = 0x13B5;
    const QUALCOMM: u32 = 0x5143;
    assert!(asked(QUALCOMM, vk::API_VERSION_1_3));
    assert!(!asked(QUALCOMM, vk::API_VERSION_1_2), "none to ask before 1.3");
    assert!(!asked(ARM, vk::API_VERSION_1_3));
}

#[test]
fn a_driver_took_what_it_was_handed_unless_it_says_it_did_not() {
    let took = |flags| {
        let mut said = DriverSaid::default();
        // SAFETY: the pipeline's word, in `said`.
        unsafe { (*said.asked().p_pipeline_creation_feedback).flags = flags };
        said.took()
    };
    type Said = vk::PipelineCreationFeedbackFlags;
    assert!(took(Said::empty()), "a driver that says nothing");
    assert!(took(Said::VALID | Said::APPLICATION_PIPELINE_CACHE_HIT));
    assert!(!took(Said::VALID), "made here");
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
