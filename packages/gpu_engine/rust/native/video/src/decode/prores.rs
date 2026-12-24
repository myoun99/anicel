//! ProRes on Windows and Android, whose own decoders read none of it: the
//! movie's box read here (`movie.rs`), each picture's bytes read through
//! media's one span reader, and FFmpeg's ProRes decoder bundled with the
//! app (`library.rs`) turning them into planes the colour law makes the
//! document's pixels of ([`colour::rgba_of_deep`]).
//!
//! 🗣️(유저 12-10, card a-prores-mov-does-not-open-on-windows -Q2 = yes —
//! 「받아도되」, FFmpeg built for it): a ProRes 422 `.mov` from an editor
//! was 「열리지 않음」 on Windows, carried and referenced alike — Media
//! Foundation has no ProRes decoder. ⚖️Where FFmpeg's is here it reads
//! every ProRes movie, whatever the OS might have installed, so a movie
//! reads the same on every Windows machine; where it is not, the OS is
//! asked as before and names the codec it cannot read.
//!
//! ProRes is all key frames: a picture is read where it lies, with no
//! walk from the one before, so a reposition moves nothing.

mod library;
mod movie;
#[cfg(test)]
mod tests;

use std::ffi::CStr;

use media::span::Span;

use self::library::{Decoder, Library, Picture};
use self::movie::Movie;
use super::{Opened, PAST_THE_END, Pixels, Rate, Why, frame_ticks, sample_due, sample_reaches, ticks_at};
use crate::colour::{self, Deep, Sums};
use crate::movie_box;

/// One ProRes movie's reader.
pub struct Reader {
    movie: Movie,
    file: Span,
    decoder: Decoder,
    pixels: Pixels,
    sums: Sums,
    /// The picture being read, its bytes as the file holds them.
    bytes: Vec<u8>,
}

impl Reader {
    /// The movie at `path` (or in `span` of it), where it is ProRes and
    /// FFmpeg's decoder is here — None, for the OS to be asked, where it is
    /// neither, or its box does not read.
    pub fn open(path: &CStr, span: Option<(i64, i64, bool)>, pixels: Pixels) -> Result<Option<(Reader, Opened)>, Why> {
        let Some(library) = Library::get() else { return Ok(None) };
        let Some(mut file) = movie_box::movie_at(path, span) else { return Ok(None) };
        let Some(movie) = movie_box::moov_read(&mut file).as_deref().and_then(Movie::of) else { return Ok(None) };
        let decoder = Decoder::new(library, movie.kind)?;
        let (width, height) = movie.stored;
        let opened = Opened {
            stored_width: width,
            stored_height: height,
            colours: movie.colours,
            decodes: pixels,
            rotation: movie.rotation,
            rate: Rate::Fraction(movie.rate.0, movie.rate.1),
            length: (movie.length, i64::from(movie.scale)),
        };
        // ⚠️Sized as STORED where the movie names no matrix, as the law
        // sizes every movie (`upright`).
        let sums = Sums::of(movie.colours, (width as usize, height as usize));
        Ok(Some((Reader { movie, file, decoder, pixels, sums, bytes: Vec::new() }, opened)))
    }

    pub fn reposition(&mut self, _index: i64, _rate: (i32, i32)) -> Result<(), Why> {
        Ok(())
    }

    /// Frame `index` at `rate` into `out`, at the stored size in the
    /// document's [`Pixels`]: the picture on time, or the last before it —
    /// what a reader that walks comes to (`walk.rs`), found in the table.
    pub fn read(&mut self, index: i64, rate: (i32, i32), out: &mut [u8], alive: &dyn Fn()) -> Result<(), Why> {
        let scale = i64::from(self.movie.scale);
        let target = self.movie.start.saturating_add(ticks_at(index, scale, rate));
        let frame = frame_ticks(scale, rate);
        let samples = &self.movie.samples;
        let at = samples.partition_point(|sample| !sample_reaches(sample.time, target, frame));
        let on_time = samples.get(at).filter(|sample| at == 0 || sample_due(sample.time, target, frame));
        let sample = *on_time.or_else(|| samples[..at].last()).ok_or(PAST_THE_END)?;
        let size = sample.size as usize;
        if self.bytes.len() < size {
            self.bytes.try_reserve_exact(size - self.bytes.len()).map_err(|_| "out of memory reading a ProRes frame")?;
            self.bytes.resize(size, 0);
        }
        let offset = i64::try_from(sample.offset).map_err(|_| "a ProRes frame past the end of the file")?;
        if self.file.read(offset, &mut self.bytes[..size]) != Some(size) {
            return Err("the movie ends inside a ProRes frame".into());
        }
        alive();
        let (pixels, sums, stored) = (self.pixels, self.sums, self.movie.stored);
        self.decoder.decode(&self.bytes[..size], |picture| laid(picture, pixels, sums, stored, out))?
    }
}

/// `picture` into `out` as the document hands its frames: RGBA by the law's
/// sums at the picture's own depth, or NV12.
fn laid(picture: &Picture, pixels: Pixels, sums: Sums, stored: (i32, i32), out: &mut [u8]) -> Result<(), Why> {
    let size = (stored.0 as usize, stored.1 as usize);
    if picture.size != size {
        return Err("a ProRes frame is not the size its movie says".into());
    }
    let deep = Deep {
        planes: [picture.planes[0], picture.planes[1], picture.planes[2]],
        strides: [picture.strides[0], picture.strides[1], picture.strides[2]],
        alpha: picture.alpha.then(|| (picture.planes[3], picture.strides[3])),
        depth: picture.depth,
        chroma_shift: picture.chroma_shift,
    };
    let laid = match pixels {
        Pixels::Rgba => colour::rgba_of_deep(&deep, size, sums, out),
        Pixels::Nv12 => colour::nv12_of_deep(&deep, size, out),
    };
    laid.then_some(()).ok_or_else(|| "the decoded frame was short".into())
}
