use crate::{machine::Machine, storage};
use anyhow::{Context, Result};
use serde::Deserialize;
use serde_json::json;
use std::io::Write;

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Drive {
    Cd,
    Floppy,
}

impl Drive {
    fn id(self) -> &'static str {
        match self {
            Self::Cd => "cd",
            Self::Floppy => "floppy",
        }
    }

    fn file(self, number: u8) -> String {
        match self {
            Self::Cd => format!("cd{number}.iso"),
            Self::Floppy => format!("floppy{number}.img"),
        }
    }

    fn notify(self, vm: &mut Machine, loaded: bool) -> Result<()> {
        let prefix = if loaded { "" } else { "no_" };
        let data = format!("{prefix}{}\n", self.id());
        vm.media
            .as_mut()
            .context("no media channel")?
            .write_all(data.as_bytes())?;
        Ok(())
    }
}

#[derive(Default)]
pub struct Drives {
    loaded: [u8; 2],
    listening: bool,
}

impl Drives {
    pub fn ready(&mut self, vm: &mut Machine) -> Result<()> {
        self.listening = true;
        for drive in [Drive::Cd, Drive::Floppy] {
            if self.loaded[drive as usize] != 0 {
                drive.notify(vm, true)?;
            }
        }
        Ok(())
    }

    /// Returns why a disk cannot be read. As in a real drive, the computer then goes on without it.
    pub fn change(
        &mut self,
        vm: &mut Machine,
        drive: Drive,
        mut number: u8,
    ) -> Result<Option<String>> {
        let id = drive.id();
        let file = drive.file(number);
        let mut unreadable = None;
        if number != 0 {
            let manifest = std::fs::read_to_string("images.sha256")?;
            if let Err(reason) = storage::verify_file(&file, &manifest) {
                unreadable = Some(format!("{file}: {reason:#}"));
                number = 0;
            }
        }
        let current = &mut self.loaded[drive as usize];
        if *current == number {
            return Ok(unreadable);
        }
        if number == 0 {
            vm.call("eject", json!({"id":id,"force":true}))?;
        } else {
            vm.call(
                "blockdev-change-medium",
                json!({
                    "id":id, "filename":file, "format":"raw", "read-only-mode":"read-only",
                    "force":true
                }),
            )?;
        }
        *current = number;
        if self.listening {
            drive.notify(vm, number != 0)?;
        }
        Ok(unreadable)
    }
}
