//! The picture of a computer: what VNC sends, and when the game gets it.
use anyhow::{bail, ensure, Result};
use std::{
    io::{self, Write},
    time::{Duration, Instant},
};
use vnc::{client::Event, Client, Rect};

pub struct Screen<'a> {
    pub display: &'a mut Client,
    pub frames: u64,
    pub bytes: u64,
    /// The game waits for a picture.
    pub want: bool,
    pixels: Vec<u8>,
    pending: bool,
    dirty: bool,
    next: Instant,
    gap: Duration,
}
impl<'a> Screen<'a> {
    pub fn new(display: &'a mut Client, fps: u32) -> Self {
        Self {
            display,
            frames: 0,
            bytes: 0,
            want: false,
            pixels: Vec::new(),
            pending: false,
            dirty: false,
            next: Instant::now(),
            gap: Duration::from_millis(1000 / u64::from(fps)),
        }
    }

    /// Take in what the display has sent.
    pub fn read(&mut self) -> Result<()> {
        while let Some(event) = self.display.poll_event() {
            let (w, h) = self.display.size();
            ensure!(w <= 2048 && h <= 1536, "display too large");
            match event {
                Event::Resize(..) => {
                    self.pixels.clear();
                    self.dirty = false
                }
                Event::Disconnected(e) => bail!("VNC lost {e:?}"),
                Event::PutPixels(area, data) => {
                    self.pixels.resize(w as usize * h as usize * 3, 0);
                    paint(&mut self.pixels, (w, h), area, &data)?;
                    self.dirty = true;
                }
                Event::EndOfFrame => self.pending = false,
                _ => (),
            }
        }
        Ok(())
    }

    /// Give the game a finished picture, or ask the display for one.
    /// Pace only the requests. A finished picture leaves at once.
    pub fn show(&mut self) -> Result<()> {
        if !self.want || self.pending || !(self.dirty || Instant::now() >= self.next) {
            return Ok(());
        }
        let (width, height) = self.display.size();
        if self.dirty {
            self.bytes += self.pixels.len() as u64;
            self.frames += 1;
            println!("{{\"w\":{width},\"h\":{height}}}");
            io::stdout().write_all(&self.pixels)?;
            io::stdout().flush()?;
            self.dirty = false;
            self.want = false;
        } else {
            let all = Rect {
                left: 0,
                top: 0,
                width,
                height,
            };
            self.display.request_update(all, !self.pixels.is_empty())?;
            self.pending = true;
            self.next = Instant::now() + self.gap;
        }
        Ok(())
    }
}

/// Copy an area of four-byte pixels into a picture of three-byte ones.
fn paint(pixels: &mut [u8], (w, h): (u16, u16), area: Rect, data: &[u8]) -> Result<()> {
    let (left, top) = (area.left as usize, area.top as usize);
    let (wide, high) = (area.width as usize, area.height as usize);
    ensure!(
        left + wide <= w as usize && top + high <= h as usize && wide > 0,
        "bad rectangle"
    );
    for (y, row) in data.chunks_exact(wide * 4).enumerate() {
        let offset = ((top + y) * w as usize + left) * 3;
        let line = pixels[offset..].as_chunks_mut::<3>().0;
        for (dst, src) in line.iter_mut().zip(row.as_chunks::<4>().0) {
            dst.copy_from_slice(&[src[2], src[1], src[0]])
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn paints_only_the_area() {
        let area = |left, width| Rect {
            left,
            top: 1,
            width,
            height: 1,
        };
        let mut pixels = vec![0; 3 * 2 * 3];
        paint(&mut pixels, (3, 2), area(1, 1), &[1, 2, 3, 9]).unwrap();
        let mut expected = vec![0; 18];
        expected[12..15].copy_from_slice(&[3, 2, 1]);
        assert_eq!(pixels, expected);
        assert!(paint(&mut pixels, (3, 2), area(2, 2), &[0; 8]).is_err());
        assert!(paint(&mut pixels, (3, 2), area(0, 0), &[]).is_err());
    }
}
