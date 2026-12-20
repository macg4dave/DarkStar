use crate::{
    machine::Machine,
    storage::{self, Speed},
};
use anyhow::{Context, Result};
use serde::Deserialize;
use serde_json::json;
use std::io::Write;

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Drive {
    Cd,
    Floppy,
    /// The disk with the sites, read as slowly as a modem. The player never sees a drive for it.
    Web,
}

impl Drive {
    fn id(self) -> &'static str {
        match self {
            Self::Cd => "cd",
            Self::Floppy => "floppy",
            Self::Web => "web",
        }
    }

    fn file(self, number: u8) -> String {
        match self {
            Self::Cd => format!("cd{number}.iso"),
            Self::Floppy => format!("floppy{number}.img"),
            Self::Web => format!("web{number}.iso"),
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

pub struct Drives {
    loaded: [u8; 3],
    listening: bool,
    speed: Option<Speed>,
}

impl Drives {
    pub fn new(speed: Option<Speed>) -> Self {
        Self {
            loaded: [0; 3],
            listening: false,
            speed,
        }
    }
    pub fn ready(&mut self, vm: &mut Machine) -> Result<()> {
        self.listening = true;
        for drive in [Drive::Cd, Drive::Floppy, Drive::Web] {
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
        if let (Some(speed), true) = (self.speed, number != 0) {
            let pace = match drive {
                Drive::Cd => speed.cd,
                Drive::Floppy => speed.floppy,
                Drive::Web => speed.modem,
            };
            // QEMU sets these for the disk in the drive, so a new disk needs them again.
            vm.call(
                "block_set_io_throttle",
                json!({
                    "id":id, "bps":u64::from(pace.kb) * 1024, "bps_rd":0, "bps_wr":0,
                    "iops":pace.seeks, "iops_rd":0, "iops_wr":0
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
