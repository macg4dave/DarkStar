use crate::line::Line;
use crate::server::{self, Modem};
use crate::storage::{Profile, BIN};
use crate::Hardware;
use anyhow::{bail, ensure, Result};
use serde::Serialize;
use serde_json::{json, Value};
use std::{
    io::{BufRead, BufReader, Write},
    net::{TcpListener, TcpStream},
    path::Path,
    process::{Child, Command, Stdio},
    sync::mpsc::{self, Receiver},
    thread,
    time::{Duration, Instant},
};
use vnc::{client::AuthChoice, Client, Encoding};
pub struct Machine {
    pub process: Child,
    replies: Receiver<Value>,
    pub media: Option<TcpStream>,
    pub modem: Option<Modem>,
}
/// What the drives have done. The CD is told apart by its device name. QEMU does not count
/// floppy requests, so that drive reports whether its motor runs.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Operations {
    disk: u64,
    cd: u64,
    floppy: bool,
}
impl Operations {
    fn count(drives: &Value) -> Self {
        let mut total = Self::default();
        for drive in drives.as_array().into_iter().flatten() {
            let count = |key: &str| drive["stats"][key].as_u64().unwrap_or(0);
            let used = match drive["qdev"].as_str() {
                Some("cd") => &mut total.cd,
                _ => &mut total.disk,
            };
            *used += count("rd_operations") + count("wr_operations");
        }
        total
    }
}
impl Drop for Machine {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}
impl Machine {
    pub fn boot(file: &str, hw: &Hardware, profile: &Profile) -> Result<(Self, Client)> {
        let listener = TcpListener::bind("127.0.0.1:0")?;

        let port = listener.local_addr()?.port();
        let console = if profile.boot_text {
            "console=tty0 video=1024x768"
        } else {
            "console=ttyS0 quiet video=1024x768"
        };
        // With snapshot, QEMU opens the file read-only and drops all writes when it ends.
        let snapshot = if profile.keep_changes { "off" } else { "on" };
        let drive = format!("file={file},format=qcow2,if=none,id=disk,snapshot={snapshot}");
        let drive = match profile.speed {
            Some(speed) => format!(
                "{drive},throttling.bps-total={},throttling.iops-total={}",
                u64::from(speed.disk.kb) * 1024,
                speed.disk.seeks
            ),
            None => drive,
        };
        let outside = [
            "-device",
            "virtio-blk-pci,drive=disk",
            "-kernel",
            "kernel",
            "-initrd",
            "initrd",
            "-append",
            console,
        ];
        let mut command = Command::new(Path::new(BIN).join("qemu-system-x86_64.exe"));
        if let Some(clock) = &profile.clock {
            command.args(["-rtc", &format!("base={clock},clock=vm")]);
        }
        if let Some(keyboard) = &profile.keyboard {
            command.args(["-k", keyboard]);
        }
        let mut serial = None;
        if profile.stations == ["home"] {
            let socket = TcpListener::bind("127.0.0.1:0")?;
            let address = socket.local_addr()?;
            serial = Some(socket);
            command.args([
                "-device",
                "virtio-scsi-pci,id=scsi",
                "-device",
                "scsi-cd,bus=scsi.0,id=cd",
                "-device",
                "isa-fdc,id=fdc",
                "-device",
                "floppy,bus=fdc.0,id=floppy,drive-type=144",
                "-chardev",
                &format!("socket,id=media,host=127.0.0.1,port={}", address.port()),
            ]);
        }
        let mut line = None;
        if profile.server {
            let socket = TcpListener::bind("127.0.0.1:0")?;
            let cable = server::cable(socket.local_addr()?.port());
            command
                .args(["-netdev", &cable])
                .args(["-device", "virtio-net-pci,netdev=line,romfile="]);
            line = Some(socket);
        }
        let mut process = command
            .args([
                "-nodefaults",
                "-no-user-config",
                "-machine",
                "q35",
                "-accel",
                "whpx",
                "-m",
                &hw.ram.to_string(),
                "-smp",
                &hw.cores.to_string(),
                "-nic",
                "none",
                "-device",
                &format!("VGA,xres={},yres={}", hw.width, hw.height),
                "-device",
                "virtio-tablet-pci",
                "-drive",
                &drive,
                "-qmp",
                "stdio",
                "-chardev",
                "ringbuf,id=events,size=65536",
                "-serial",
                "chardev:events",
                "-display",
                "none",
                "-vnc",
                &format!("127.0.0.1:{},reverse=on,lock-key-sync=off", port),
            ])
            .args(if profile.disk_boot {
                // Only the hard disk is bootable, so a disk left in a drive does not stop the start.
                &[
                    "-device",
                    "virtio-blk-pci,drive=disk,bootindex=0",
                    "-boot",
                    "strict=on",
                ][..]
            } else {
                &outside[..]
            })
            .args(if profile.stations == ["home"] {
                &["-serial", "chardev:media"][..]
            } else {
                &[]
            })
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let reader = BufReader::new(process.stdout.take().unwrap());
        let (tx, replies) = mpsc::sync_channel(32);
        thread::spawn(move || {
            for line in reader.lines().map_while(Result::ok) {
                if let Ok(v) = serde_json::from_str::<Value>(&line) {
                    if v.get("event").is_none() && tx.send(v).is_err() {
                        break;
                    }
                }
            }
        });
        let mut vm = Self {
            process,
            replies,
            media: None,
            modem: None,
        };
        ensure!(vm.read()?["QMP"].is_object(), "missing QMP greeting");
        vm.call("qmp_capabilities", json!({}))?;
        if let Some(socket) = serial {
            let channel = vm.accept(socket)?;
            channel.set_write_timeout(Some(Duration::from_secs(1)))?;
            vm.media = Some(channel);
        }
        if let Some(socket) = line {
            let kb = profile.speed.map_or(1000, |speed| speed.modem_kb);
            vm.modem = Some(Modem::new(Line::new(vm.accept(socket)?, kb)?));
        }
        let stream = vm.accept(listener)?;
        let mut client = Client::from_tcp_stream(stream, false, |_| Some(AuthChoice::None))?;

        client.set_encodings(&[Encoding::Raw, Encoding::DesktopSize])?;
        Ok((vm, client))
    }
    fn accept(&self, listener: TcpListener) -> Result<TcpStream> {
        listener.set_nonblocking(true)?;
        let start = Instant::now();
        let (stream, addr) = loop {
            match listener.accept() {
                Ok(pair) => break pair,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(e.into()),
            }
            ensure!(start.elapsed().as_secs() < 5, "QEMU connection timeout");
            thread::sleep(Duration::from_millis(20));
        };
        crate::host::verify(
            self.process.id(),
            listener.local_addr()?.port(),
            addr.port(),
        )?;
        stream.set_nonblocking(false)?;
        stream.set_nodelay(true)?;
        Ok(stream)
    }

    fn read(&self) -> Result<Value> {
        Ok(self.replies.recv_timeout(Duration::from_secs(8))?)
    }
    /// Whether the guest has switched itself off. Its connections can close just before it exits.
    pub fn switched_off(&mut self) -> bool {
        let start = Instant::now();
        while start.elapsed().as_secs() < 3 {
            if let Ok(Some(exit)) = self.process.try_wait() {
                return exit.success();
            }
            thread::sleep(Duration::from_millis(20))
        }
        false
    }
    /// Reads and writes so far, for the disk light and the sounds of each drive.
    pub fn operations(&mut self) -> Result<Operations> {
        let drives = self.call("query-blockstats", json!({}))?;
        let mut used = Operations::count(&drives);
        if self.media.is_some() {
            // The digital output register of the floppy controller. Reading it changes nothing.
            let command = json!({"command-line":"i /1xb 0x3f2"});
            let reply = self.call("human-monitor-command", command)?;
            used.floppy = motor(reply.as_str().unwrap_or_default());
        }
        Ok(used)
    }
    pub fn call(&mut self, name: &str, args: Value) -> Result<Value> {
        writeln!(
            self.process.stdin.as_mut().unwrap(),
            "{}",
            json!({"execute":name,"arguments":args})
        )?;
        let reply = self.read()?;
        if let Some(error) = reply.get("error") {
            bail!("{error}")
        }
        Ok(reply["return"].clone())
    }
}
/// Whether the first floppy motor is on, from a monitor reply such as "portb[0x03f2] = 0x1c".
fn motor(reply: &str) -> bool {
    let value = reply.rsplit("0x").next().unwrap_or_default().trim();
    u8::from_str_radix(value, 16).is_ok_and(|bits| bits & 0x10 != 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drives_are_counted_apart() {
        let drive = |name: &str, reads: u64, writes: u64| json!({"qdev":name,"stats":{"rd_operations":reads,"wr_operations":writes}});
        let disk = "/machine/peripheral-anon/device[0]/virtio-backend";
        let used = Operations::count(&json!([drive(disk, 5, 2), drive("cd", 3, 0),]));
        assert_eq!(json!(used), json!({"disk":7,"cd":3,"floppy":false}));
    }

    #[test]
    fn floppy_motor_is_one_bit() {
        assert!(motor("portb[0x03f2] = 0x1c\r\n"));
        assert!(!motor("portb[0x03f2] = 0x0c\r\n"));
        assert!(!motor("unknown command"));
    }
}
