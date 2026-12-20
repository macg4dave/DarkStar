//! The hidden server behind the made-up Internet. It is a second, tiny virtual machine without a
//! screen. A call starts it with one set of sites, and hanging up ends it.
use crate::{host, line::Line, storage};
use anyhow::{Context, Result};
use std::{
    io::{BufRead, BufReader},
    net::{TcpListener, TcpStream},
    path::Path,
    process::{Child, Command, Stdio},
    sync::mpsc::{self, Receiver},
    thread,
    time::{Duration, Instant},
};

const START: Duration = Duration::from_secs(20);

struct Server {
    process: Child,
    ready: Receiver<()>,
    line: TcpListener,
    began: Instant,
}
impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}
impl Server {
    fn start(sites: &str) -> Result<Self> {
        let line = TcpListener::bind("127.0.0.1:0")?;
        line.set_nonblocking(true)?;
        let port = line.local_addr()?.port();
        let mut process = Command::new(Path::new(storage::BIN).join("qemu-system-x86_64.exe"))
            .args(["-nodefaults", "-no-user-config", "-machine", "q35"])
            .args(["-accel", "whpx", "-m", "128", "-display", "none"])
            .args(["-kernel", "server.kernel", "-initrd", "server.initrd"])
            .args(["-append", "console=ttyS0 quiet", "-serial", "stdio"])
            .args([
                "-drive",
                &format!("file={sites},if=virtio,format=raw,readonly=on"),
            ])
            .args(["-netdev", &cable(port)])
            .args(["-device", "virtio-net-pci,netdev=line,romfile="])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .spawn()?;
        let output = BufReader::new(process.stdout.take().context("no server output")?);
        let (tell, ready) = mpsc::channel();
        thread::spawn(move || {
            for text in output.lines().map_while(Result::ok) {
                if text.trim() == "SERVER_READY" {
                    let _ = tell.send(());
                }
            }
        });
        Ok(Self {
            process,
            ready,
            line,
            began: Instant::now(),
        })
    }
    /// The server's end of the line, as soon as it can answer.
    fn answer(&mut self) -> Result<Option<TcpStream>> {
        if self.ready.try_recv().is_err() {
            anyhow::ensure!(self.process.try_wait()?.is_none(), "the server stopped");
            anyhow::ensure!(self.began.elapsed() < START, "the server does not answer");
            return Ok(None);
        }
        let (stream, peer) = self.line.accept()?;
        host::verify(
            self.process.id(),
            self.line.local_addr()?.port(),
            peer.port(),
        )?;
        stream.set_nodelay(true)?;
        Ok(Some(stream))
    }
}

/// QEMU's end of the line. It can only ever reach the port of this service.
pub fn cable(port: u16) -> String {
    format!("stream,id=line,server=off,addr.type=inet,addr.host=127.0.0.1,addr.port={port}")
}

pub struct Modem {
    line: Line,
    number: u8,
    server: Option<Server>,
    waiting: bool,
}
impl Modem {
    pub fn new(line: Line) -> Self {
        Self {
            line,
            number: 0,
            server: None,
            waiting: false,
        }
    }
    /// Call a set of sites. Zero hangs up.
    pub fn dial(&mut self, number: u8) -> Result<()> {
        if self.number == number {
            return Ok(());
        }
        self.line.hang_up();
        self.server = None;
        self.waiting = false;
        self.number = 0;
        if number != 0 {
            let sites = format!("web{number}.iso");
            let manifest = std::fs::read_to_string("images.sha256")?;
            for file in ["server.kernel", "server.initrd", &sites] {
                storage::verify_file(file, &manifest)?;
            }
            self.server = Some(Server::start(&sites)?);
            self.number = number;
            self.waiting = true;
        }
        Ok(())
    }
    /// True once, when the server has answered the call.
    pub fn answered(&mut self) -> Result<bool> {
        let Some(server) = self.server.as_mut().filter(|_| self.waiting) else {
            return Ok(false);
        };
        let Some(stream) = server.answer()? else {
            return Ok(false);
        };
        self.line.connect(stream)?;
        self.waiting = false;
        Ok(true)
    }
}
