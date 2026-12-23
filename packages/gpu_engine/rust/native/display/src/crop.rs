//! What of a picture lies on the window, where its corner lies past the
//! window's own.
//!
//! ⚠️Android's compositor takes no place that begins before the window does:
//! asked for one, it moves the whole picture to the window's edge
//! (관제 2026-12-24, on a Galaxy Tab: a canvas panned past the window's top
//! stood lower beneath it than in the app's own frames). No thread and no
//! platform in it: every host's tests run its cases.

/// Pixels, [left, top, right, bottom).
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Rect {
    pub(crate) left: i32,
    pub(crate) top: i32,
    pub(crate) right: i32,
    pub(crate) bottom: i32,
}

/// The pixels of a picture of `size` that lie on the window, its corner at
/// `at` of the window's, and where: past the window's right and bottom too,
/// where the compositor cuts it itself. None where none of them do.
pub(crate) fn on_the_window(size: (i32, i32), at: (i32, i32)) -> Option<(Rect, Rect)> {
    let (left, top) = ((-at.0).max(0), (-at.1).max(0));
    let (right, bottom) = size;
    (left < right && top < bottom).then(|| {
        (
            Rect { left, top, right, bottom },
            Rect { left: at.0 + left, top: at.1 + top, right: at.0 + right, bottom: at.1 + bottom },
        )
    })
}

#[cfg(test)]
mod tests {
    use super::{Rect, on_the_window};

    fn rect(left: i32, top: i32, right: i32, bottom: i32) -> Rect {
        Rect { left, top, right, bottom }
    }

    #[test]
    fn a_picture_that_begins_on_the_window_is_put_there_whole() {
        assert_eq!(on_the_window((30, 20), (5, 7)), Some((rect(0, 0, 30, 20), rect(5, 7, 35, 27))));
        assert_eq!(on_the_window((30, 20), (0, 0)), Some((rect(0, 0, 30, 20), rect(0, 0, 30, 20))));
    }

    #[test]
    fn one_that_begins_before_it_is_cut_there_and_each_pixel_stands_where_it_would() {
        for at in [(-4, 7), (5, -9), (-4, -9), (-29, -19)] {
            let (of_it, place) = on_the_window((30, 20), at).expect("some of it");
            assert_eq!((place.left, place.top), (at.0.max(0), at.1.max(0)), "{at:?}");
            // No larger and no smaller, and moved by as much as it was asked.
            assert_eq!((place.left - of_it.left, place.top - of_it.top), at);
            assert_eq!((place.right - of_it.right, place.bottom - of_it.bottom), at);
            assert_eq!((of_it.right, of_it.bottom), (30, 20));
        }
    }

    #[test]
    fn one_that_ends_before_the_window_begins_is_not_on_it() {
        assert_eq!(on_the_window((30, 20), (-30, 0)), None);
        assert_eq!(on_the_window((30, 20), (0, -20)), None);
        assert_eq!(on_the_window((30, 20), (-400, 3)), None);
    }
}
