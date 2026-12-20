//! Pages that the guest prints. A page is a picture of one fixed size and the words on it. The line
//! only comes out of the guest, and nothing on it is ever run, opened or used as a name.
use anyhow::{ensure, Context, Result};
use flate2::read::GzDecoder;
use serde_json::json;
use std::{
    io::{self, BufRead, BufReader, Read, Write},
    net::TcpStream,
    sync::mpsc::{self, Receiver, TryRecvError},
    thread,
};

/// A4 at 150 dots an inch. tools/vm/core/files/usr/local/bin/lpr draws the same size.
pub const WIDE: usize = 1240;
pub const HIGH: usize = 1754;
const PICTURE: usize = WIDE * HIGH * 3;
/// Most bytes of a packed picture and of the words on a page.
const PACKED: u64 = 8 << 20;
const WORDS: u64 = 16_000;

#[derive(Debug, PartialEq, Eq)]
pub struct Page {
    dots: Vec<u8>,
    words: String,
}

impl Page {
    fn read(line: &mut impl BufRead) -> Result<Option<Self>> {
        let mut header = Vec::new();
        line.by_ref().take(32).read_until(b'\n', &mut header)?;
        if header.is_empty() {
            return Ok(None);
        }
        let header = std::str::from_utf8(&header)?;
        let mut parts = header
            .strip_prefix("PAGE ")
            .and_then(|rest| rest.strip_suffix('\n'))
            .context("no page")?
            .split(' ');
        let mut size = |most: u64| -> Result<u64> {
            let size = parts.next().context("no size")?.parse()?;
            ensure!(size <= most, "page too large");
            Ok(size)
        };
        let (packed, words) = (size(PACKED)?, size(WORDS)?);
        ensure!(parts.next().is_none(), "unknown page");
        let mut body = vec![0; packed as usize];
        line.read_exact(&mut body)?;
        let mut dots = Vec::with_capacity(PICTURE + 1);
        GzDecoder::new(&body[..])
            .take(PICTURE as u64 + 1)
            .read_to_end(&mut dots)?;
        ensure!(dots.len() == PICTURE, "wrong picture size");
        let mut text = vec![0; words as usize];
        line.read_exact(&mut text)?;
        let words = String::from_utf8_lossy(&text)
            .chars()
            .filter(|c| !c.is_control() || *c == '\n')
            .collect();
        Ok(Some(Self { dots, words }))
    }

    /// Give it to the game as one reply and the dots.
    fn show(&self) -> Result<()> {
        println!("{}", json!({"paper":[WIDE, HIGH],"words":self.words}));
        io::stdout().write_all(&self.dots)?;
        io::stdout().flush()?;
        Ok(())
    }
}

/// The line from the guest. It holds one page back until the printer in the room is ready, so
/// everything behind that page waits in the computer.
pub struct Printer {
    pages: Receiver<Result<Page>>,
    ready: bool,
}

impl Printer {
    pub fn new(line: TcpStream) -> Self {
        let (tx, pages) = mpsc::sync_channel(0);
        thread::spawn(move || {
            let mut line = BufReader::new(line);
            while let Some(page) = Page::read(&mut line).transpose() {
                let broken = page.is_err();
                if tx.send(page).is_err() || broken {
                    return;
                }
            }
        });
        Self {
            pages,
            ready: false,
        }
    }

    /// The printer can take one page.
    pub fn feed(&mut self) {
        self.ready = true;
    }

    /// Nonsense on the line ends printing until the next start. It is no fault of the computer.
    pub fn serve(&mut self) -> Result<()> {
        if !self.ready {
            return Ok(());
        }
        match self.pages.try_recv() {
            Ok(Ok(page)) => {
                self.ready = false;
                page.show()?;
            }
            Ok(Err(reason)) => println!("{}", json!({"unprintable":format!("{reason:#}")})),
            Err(TryRecvError::Empty | TryRecvError::Disconnected) => {}
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use flate2::{write::GzEncoder, Compression};

    fn sent(dots: usize, words: &[u8]) -> Vec<u8> {
        let mut gz = GzEncoder::new(Vec::new(), Compression::fast());
        gz.write_all(&vec![200; dots]).unwrap();
        let gz = gz.finish().unwrap();
        let mut line = format!("PAGE {} {}\n", gz.len(), words.len()).into_bytes();
        line.extend(gz);
        line.extend(words);
        line
    }

    #[test]
    fn pages_follow_each_other() {
        let line = [sent(PICTURE, b"One\x07\nline"), sent(PICTURE, b"")].concat();
        let mut line = &line[..];
        let page = Page::read(&mut line).unwrap().unwrap();
        assert_eq!(
            (page.dots.len(), page.words.as_str()),
            (PICTURE, "One\nline")
        );
        assert_eq!(Page::read(&mut line).unwrap().unwrap().words, "");
        assert_eq!(Page::read(&mut line).unwrap(), None);
    }

    #[test]
    fn only_whole_pages_are_taken() {
        let cut = sent(PICTURE, b"words");
        let big = format!("PAGE {} 0\n", PACKED + 1).into_bytes();
        for line in [
            sent(PICTURE - 1, b""),
            sent(PICTURE + 1, b""),
            cut[..cut.len() - 1].to_vec(),
            big,
            b"PAGE 1 1 1\n..".to_vec(),
            b"PAGE -1 0\n".to_vec(),
            b"ATRIUM_OPEN\n".to_vec(),
            vec![b'x'; 100],
        ] {
            assert!(Page::read(&mut &line[..]).is_err());
        }
    }
}
