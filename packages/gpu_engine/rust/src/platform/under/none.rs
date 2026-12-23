//! Where no screen of the engine's can lie beneath the app's window: none is
//! made.

use super::super::Surface;
use super::Came;
use crate::device::Engine;

pub(crate) use super::NotRead as ReadBeneath;

pub(super) const SURFACES_MORE: u32 = 0;

pub enum Under {}

impl Under {
    pub(super) fn show(&mut self, _: &Engine, _: &Surface, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    pub(super) fn show_marked(&mut self, _: &Engine, _: &Surface, _: (i32, i32)) -> Option<()> {
        match *self {}
    }

    pub(super) fn reads(&mut self, _: &Engine, _: &Surface, _: (u32, u32), _: Came) -> Option<()> {
        match *self {}
    }

    pub(super) fn look(&mut self, _: Came) {
        match *self {}
    }
}
