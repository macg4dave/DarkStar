use crate::line::Line;
use crate::printer::Printer;
use crate::server::{self, Modem};
use crate::storage::{qemu, Profile, ACCELERATORS};
use crate::Hardware;
use anyhow::{bail, ensure, Context, Result};
use serde::Serialize;
use serde_json::{json, Value};
use std::{
    io::{BufRead, BufReader, Write},
    net::{TcpListener, TcpStream},
    process::{Child, ChildStdout, Command, Stdio},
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
    pub printer: Option<Printer>,
}
/// What the drives and the modem have done. The CD is told apart by its device name. QEMU does not
/// count floppy requests, so that drive reports whether its motor runs. Sent and received count
/// packets on the telephone line.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Operations {
    disk: u64,
    cd: u64,
    floppy: bool,
    sent: u64,
    received: u64,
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
/// What QEMU answers, without the events it sends by itself.
fn replies(output: ChildStdout) -> Receiver<Value> {
    let (tx, replies) = mpsc::sync_channel(32);
    thread::spawn(move || {
        for line in BufReader::new(output).lines().map_while(Result::ok) {
            if let Ok(value) = serde_json::from_str::<Value>(&line) {
                if value.get("event").is_none() && tx.send(value).is_err() {
                    break;
                }
            }
        }
    });
    replies
}

/// QEMU with what every computer has in common. What the caller adds is all it gets.
pub fn emulator() -> Result<Command> {
    let mut command = Command::new(qemu("qemu-system-x86_64.exe")?);
    command
        .args(["-nodefaults", "-no-user-config", "-machine", "q35"])
        .args(ACCELERATORS);
    Ok(command)
}

/// A free port that only this PC can reach.
pub fn listen() -> Result<(TcpListener, u16)> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let port = listener.local_addr()?.port();
    Ok((listener, port))
}

/// The processor, memory, display and the lines the service reads.
fn basics(command: &mut Command, hw: &Hardware, profile: &Profile, port: u16) {
    if let Some(clock) = &profile.clock {
        command.args(["-rtc", &format!("base={clock},clock=vm")]);
    }
    if let Some(keyboard) = &profile.keyboard {
        command.args(["-k", keyboard]);
    }
    let vnc = format!("127.0.0.1:{port},reverse=on,lock-key-sync=off");
    command
        .args(["-m", &hw.ram.to_string(), "-smp", &hw.cores.to_string()])
        .args(["-nic", "none", "-device", "virtio-tablet-pci"])
        .args([
            "-device",
            &format!("VGA,xres={},yres={}", hw.width, hw.height),
        ])
        .args(["-qmp", "stdio", "-display", "none", "-vnc", &vnc])
        .args(["-chardev", "ringbuf,id=events,size=65536"])
        .args(["-serial", "chardev:events"]);
}

/// The hard disk and what starts from it.
fn disk(command: &mut Command, file: &str, profile: &Profile) {
    // With snapshot, QEMU opens the file read-only and drops all writes when it ends.
    let snapshot = if profile.keep_changes { "off" } else { "on" };
    let mut drive = format!("file={file},format=qcow2,if=none,id=disk,snapshot={snapshot}");
    if let Some(speed) = profile.speed {
        drive += &format!(
            ",throttling.bps-total={},throttling.iops-total={}",
            u64::from(speed.disk.kb) * 1024,
            speed.disk.seeks
        );
    }
    command.args(["-drive", &drive]);
    if profile.disk_boot {
        // Only the hard disk is bootable, so a disk left in a drive does not stop the start.
        command
            .args(["-device", "virtio-blk-pci,drive=disk,bootindex=0"])
            .args(["-boot", "strict=on"]);
        return;
    }
    let console = if profile.boot_text {
        "console=tty0 video=1024x768"
    } else {
        "console=ttyS0 quiet video=1024x768"
    };
    command
        .args(["-device", "virtio-blk-pci,drive=disk"])
        .args(["-kernel", "kernel", "-initrd", "initrd"])
        .args(["-append", console]);
}

/// The CD and floppy drives, and the line that tells the guest about them.
fn drives(command: &mut Command, port: u16) {
    let channel = format!("socket,id=media,host=127.0.0.1,port={port}");
    command
        .args(["-device", "virtio-scsi-pci,id=scsi"])
        .args(["-device", "scsi-cd,bus=scsi.0,id=cd"])
        .args(["-device", "isa-fdc,id=fdc"])
        .args(["-device", "floppy,bus=fdc.0,id=floppy,drive-type=144"])
        .args(["-chardev", &channel, "-serial", "chardev:media"]);
}

/// The line on which printed pages leave the guest.
fn paper(command: &mut Command, port: u16) {
    let channel = format!("socket,id=printer,host=127.0.0.1,port={port}");
    command
        .args(["-device", "virtio-serial-pci", "-chardev", &channel])
        .args(["-device", "virtserialport,chardev=printer,name=printer"]);
}

impl Machine {
    pub fn boot(file: &str, hw: &Hardware, profile: &Profile) -> Result<(Self, Client)> {
        let (picture, port) = listen()?;
        let mut command = emulator()?;
        basics(&mut command, hw, profile, port);
        disk(&mut command, file, profile);
        let media = profile.home().then(listen).transpose()?;
        if let Some((_, port)) = &media {
            drives(&mut command, *port);
        }
        let pages = profile.home().then(listen).transpose()?;
        if let Some((_, port)) = &pages {
            paper(&mut command, *port);
        }
        let line = profile.server.then(listen).transpose()?;
        if let Some((_, port)) = &line {
            server::plug_in(&mut command, *port);
        }
        let mut process = command
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let replies = replies(process.stdout.take().context("no QEMU output")?);
        let mut vm = Self {
            process,
            replies,
            media: None,
            modem: None,
            printer: None,
        };
        ensure!(vm.read()?["QMP"].is_object(), "missing QMP greeting");
        vm.call("qmp_capabilities", json!({}))?;
        if let Some((socket, _)) = media {
            let channel = vm.accept(socket)?;
            channel.set_write_timeout(Some(Duration::from_secs(1)))?;
            vm.media = Some(channel);
        }
        if let Some((socket, _)) = pages {
            vm.printer = Some(Printer::new(vm.accept(socket)?));
        }
        if let Some((socket, _)) = line {
            let kb = profile.speed.map_or(1000, |speed| speed.modem_kb);
            vm.modem = Some(Modem::new(Line::new(vm.accept(socket)?, kb)?));
        }
        let stream = vm.accept(picture)?;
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
    /// Reads, writes and packets so far, for the lights and the sounds of each drive.
    pub fn operations(&mut self) -> Result<Operations> {
        let drives = self.call("query-blockstats", json!({}))?;
        let mut used = Operations::count(&drives);
        if self.media.is_some() {
            // The digital output register of the floppy controller. Reading it changes nothing.
            let command = json!({"command-line":"i /1xb 0x3f2"});
            let reply = self.call("human-monitor-command", command)?;
            used.floppy = motor(reply.as_str().unwrap_or_default());
        }
        if let Some(modem) = &self.modem {
            (used.sent, used.received) = modem.carried();
        }
        Ok(used)
    }
    pub fn call(&mut self, name: &str, args: Value) -> Result<Value> {
        writeln!(
            self.process.stdin.as_mut().context("no QEMU input")?,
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
        assert_eq!(
            json!(used),
            json!({"disk":7,"cd":3,"floppy":false,"sent":0,"received":0})
        );
    }

    #[test]
    fn floppy_motor_is_one_bit() {
        assert!(motor("portb[0x03f2] = 0x1c\r\n"));
        assert!(!motor("portb[0x03f2] = 0x0c\r\n"));
        assert!(!motor("unknown command"));
    }
}
