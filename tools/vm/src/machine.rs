use crate::storage::BIN;
use anyhow::{bail, ensure, Result};
use serde_json::{json, Value};
use std::{
    io::{BufRead, BufReader, Write},
    net::TcpListener,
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
}
impl Drop for Machine {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}
impl Machine {
    pub fn boot(file: &str, ram: u32, cores: u32) -> Result<(Self, Client)> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        listener.set_nonblocking(true)?;
        let port = listener.local_addr()?.port();
        let mut process = Command::new(Path::new(BIN).join("qemu-system-x86_64.exe"))
            .args([
                "-nodefaults",
                "-no-user-config",
                "-machine",
                "q35",
                "-accel",
                "whpx",
                "-m",
                &ram.to_string(),
                "-smp",
                &cores.to_string(),
                "-nic",
                "none",
                "-device",
                "VGA",
                "-device",
                "virtio-tablet-pci",
                "-kernel",
                "kernel",
                "-initrd",
                "initrd",
                "-append",
                "console=ttyS0 quiet video=1024x768",
                "-drive",
                &format!("file={file},format=qcow2,if=virtio"),
                "-qmp",
                "stdio",
                "-chardev",
                "ringbuf,id=events,size=65536",
                "-serial",
                "chardev:events",
                "-display",
                "none",
                "-vnc",
                &format!("127.0.0.1:{},reverse=on", port),
            ])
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
        let mut vm = Self { process, replies };
        ensure!(vm.read()?["QMP"].is_object(), "missing QMP greeting");
        vm.call("qmp_capabilities", json!({}))?;
        let start = Instant::now();
        let (stream, addr) = loop {
            if let Ok(s) = listener.accept() {
                break s;
            }
            ensure!(start.elapsed().as_secs() < 5, "VNC timeout");
            thread::sleep(Duration::from_millis(20))
        };
        crate::host::verify(vm.process.id(), port, addr.port())?;
        stream.set_nonblocking(false)?;
        stream.set_nodelay(true)?;

        let mut client = Client::from_tcp_stream(stream, false, |_| Some(AuthChoice::None))?;

        client.set_encodings(&[Encoding::Raw, Encoding::DesktopSize])?;
        Ok((vm, client))
    }
    fn read(&self) -> Result<Value> {
        Ok(self.replies.recv_timeout(Duration::from_secs(8))?)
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
