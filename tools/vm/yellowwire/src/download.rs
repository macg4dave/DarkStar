//! Downloads as they were on a modem. Only a file that the story lets through ever arrives. Every
//! other one starts well, slows to a crawl and stops short of the end. A file that arrives is kept
//! on the desktop.
use crate::search::File;
use anyhow::{Context, Result};
use std::path::{Path, PathBuf};

/// KB a second at first, and once it has gone wrong.
const GOOD: f64 = 5.0;
const CRAWL: f64 = 0.1;
/// When it goes wrong: after this many seconds, or this part of a small file.
const HOPE: f64 = 40.0;
const HOPE_PART: f64 = 0.6;
/// Seconds in which the speed falls to about a third.
const FALL: f64 = 12.0;
/// The most that arrives of a file that never does.
const NEARLY: f64 = 0.99;

#[derive(Debug, Clone)]
pub struct Download {
    pub file: File,
    /// KB here so far, and KB a second now.
    pub got: f64,
    pub speed: f64,
    /// Seconds since it went wrong.
    wrong: Option<f64>,
    age: f64,
    seed: u32,
}

impl Download {
    pub fn new(file: File, seed: u32) -> Self {
        Self {
            file,
            got: 0.0,
            speed: 0.0,
            wrong: None,
            age: 0.0,
            seed: seed | 1,
        }
    }

    /// Let some seconds pass. Sharing is how many downloads have the line. None means offline.
    pub fn pass(&mut self, seconds: f64, sharing: Option<usize>) {
        let Some(sharing) = sharing.filter(|_| !self.done()) else {
            self.speed = 0.0;
            return;
        };
        let size = f64::from(self.file.kb);
        self.age += seconds;
        let late = self.age > HOPE || self.got > size * HOPE_PART;
        if let Some(wrong) = self.wrong.as_mut() {
            *wrong += seconds;
        } else if late && !self.file.arrives {
            self.wrong = Some(0.0);
        }
        let sink = self.wrong.map_or(1.0, |wrong| (-wrong / FALL).exp());
        let wobble = 0.85 + 0.3 * self.random();
        // They share the good part of the line. The crawl is as slow as it gets.
        let good = (GOOD - CRAWL) * sink / sharing.max(1) as f64;
        self.speed = (CRAWL + good) * wobble;
        let most = if self.file.arrives {
            size
        } else {
            size * NEARLY
        };
        let before = self.got;
        self.got = (self.got + self.speed * seconds).min(most);
        if self.got <= before {
            self.speed = 0.0;
        }
    }

    pub fn done(&self) -> bool {
        self.got >= f64::from(self.file.kb)
    }

    /// Whole percent, never rounded up to a false finish.
    pub fn percent(&self) -> u32 {
        (self.got / f64::from(self.file.kb) * 100.0) as u32
    }

    /// Time left at the speed of this moment, as hopeless as it was then.
    pub fn left(&self) -> String {
        if self.done() {
            return String::new();
        }
        if self.speed <= 0.0 {
            return "unknown".to_owned();
        }
        let seconds = ((f64::from(self.file.kb) - self.got) / self.speed) as u64;
        match seconds {
            0..60 => format!("{seconds} sec"),
            60..3600 => format!("{} min", seconds / 60),
            3600..86400 => format!("{} hr {} min", seconds / 3600, seconds / 60 % 60),
            86400..172_800 => "1 day".to_owned(),
            _ => format!("{} days", seconds / 86400),
        }
    }

    /// Put the finished file in the folder, under its own name or the first free one with a number.
    /// It holds as many zero bytes as its size, until the story gives it more.
    pub fn keep(&self, folder: &Path) -> Result<PathBuf> {
        let name = self.file.name.replace('/', "-");
        let name = name.trim_start_matches('.');
        let (stem, ending) = name.rsplit_once('.').unwrap_or((name, ""));
        let path = (0..)
            .map(|n| match (n, ending) {
                (0, _) => folder.join(name),
                (_, "") => folder.join(format!("{stem} ({n})")),
                _ => folder.join(format!("{stem} ({n}).{ending}")),
            })
            .find(|path| !path.exists())
            .expect("some number is free");
        // Written whole before it gets its name, so a half file never looks finished.
        let part = folder.join(format!(".{name}.part"));
        let bytes = vec![0; self.file.kb as usize * 1024];
        std::fs::write(&part, bytes).with_context(|| part.display().to_string())?;
        std::fs::rename(&part, &path).with_context(|| path.display().to_string())?;
        Ok(path)
    }

    /// A number from 0 to 1 that only depends on the seed.
    fn random(&mut self) -> f64 {
        self.seed ^= self.seed << 13;
        self.seed ^= self.seed >> 17;
        self.seed ^= self.seed << 5;
        f64::from(self.seed) / f64::from(u32::MAX)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn download(kb: u32, arrives: bool) -> Download {
        let name = "a.mp3".to_owned();
        Download::new(File { kb, name, arrives }, 7)
    }

    fn wait(one: &mut Download, seconds: usize) {
        for _ in 0..seconds {
            one.pass(1.0, Some(1));
        }
    }

    #[test]
    fn other_files_start_well_and_never_come() {
        for kb in [1, 33, 180, 4212, 716_800] {
            let mut one = download(kb, false);
            one.pass(1.0, Some(1));
            assert!(
                kb == 1 || one.speed > 4.0,
                "{kb} KB starts at {}",
                one.speed
            );
            wait(&mut one, 600);
            assert!(one.speed < 0.2, "{kb} KB still goes at {}", one.speed);
            wait(&mut one, 14 * 86400);
            assert!(!one.done() && one.percent() < 100, "{kb} KB arrived");
        }
    }

    #[test]
    fn the_time_left_climbs() {
        let mut song = download(4212, false);
        wait(&mut song, 10);
        assert!(song.left().ends_with(" min") && !song.left().contains("hr"));
        wait(&mut song, 290);
        assert!(song.left().contains("hr"), "{}", song.left());
        let mut film = download(716_800, false);
        wait(&mut film, 300);
        assert!(film.left().ends_with(" days"), "{}", film.left());
    }

    #[test]
    fn the_wanted_file_arrives_at_the_speed_of_a_modem() {
        let mut one = download(500, true);
        wait(&mut one, 80);
        assert!(!one.done());
        wait(&mut one, 50);
        assert!(one.done() && one.percent() == 100);
    }

    #[test]
    fn arrived_files_are_kept_under_a_free_name() {
        let folder = std::env::temp_dir().join(format!("yellowwire-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let mut one = download(2, true);
        one.file.name = "Song.mp3.exe".to_owned();
        let first = one.keep(&folder).unwrap();
        let second = one.keep(&folder).unwrap();
        let names = [&first, &second].map(|path| path.file_name().unwrap().to_owned());
        assert_eq!(names, ["Song.mp3.exe", "Song.mp3 (1).exe"]);
        assert_eq!(std::fs::metadata(&second).unwrap().len(), 2048);
        assert_eq!(std::fs::read_dir(&folder).unwrap().count(), 2);
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn nothing_comes_without_the_line() {
        let mut one = download(500, true);
        wait(&mut one, 10);
        let before = one.got;
        one.pass(60.0, None);
        assert!(one.got == before && one.speed == 0.0 && one.left() == "unknown");
        let mut shared = download(500, true);
        shared.pass(1.0, Some(4));
        assert!(shared.speed < 1.6);
        for _ in 0..600 {
            shared.file.arrives = false;
            shared.pass(1.0, Some(4));
        }
        assert!((0.05..0.15).contains(&shared.speed), "{}", shared.speed);
    }
}
