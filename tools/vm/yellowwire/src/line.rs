//! YellowWire on the telephone line. It dials as the Internet icon does, and fetches as many bytes
//! from the hidden server as its downloads show, so that the lamps of the modem flicker with them
//! and lifting the telephone really stops them. The hidden server is its only peer.
use std::{
    io::{self, Write},
    net::{SocketAddr, TcpStream},
    path::Path,
    process::{Child, Command},
    sync::{
        Arc,
        atomic::{AtomicU32, Ordering},
    },
    thread,
    time::Duration,
};

/// The guest has this file while the modem is connected.
const ONLINE: &str = "/run/online";
/// search.local, which sends zero bytes when asked. See tools/vm/server/search/cgi-bin/peer.
const PEER: &str = "10.78.0.1:80";
/// The most bytes that wait for the line, which is also the most the server sends at once.
const WAITING: u32 = 16384;

pub fn online() -> bool {
    Path::new(ONLINE).exists()
}

pub struct Line {
    dialling: Option<Child>,
    waiting: Arc<AtomicU32>,
}

impl Line {
    /// Starts the thread that fetches.
    pub fn open() -> Self {
        let waiting = Arc::new(AtomicU32::new(0));
        let shared = waiting.clone();
        thread::spawn(move || fetch_forever(&shared));
        Self {
            dialling: None,
            waiting,
        }
    }

    /// Dial, unless online or dialling already. The Internet's own window shows the call.
    pub fn dial(&mut self) {
        let busy = self
            .dialling
            .as_mut()
            .is_some_and(|call| matches!(call.try_wait(), Ok(None)));
        if !busy && !online() {
            let call = Command::new("/usr/local/bin/dial")
                .arg("--no-browser")
                .spawn();
            self.dialling = call.ok();
        }
    }

    /// Ask the line to carry this many more bytes. More than fit are forgotten.
    pub fn carry(&self, bytes: f64) {
        let bytes = (bytes as u32).min(WAITING);
        self.waiting.fetch_add(bytes, Ordering::Relaxed);
        self.waiting.fetch_min(WAITING, Ordering::Relaxed);
    }
}

fn fetch_forever(waiting: &AtomicU32) {
    loop {
        let bytes = waiting.swap(0, Ordering::Relaxed);
        if bytes == 0 || !online() || fetch(bytes).is_err() {
            thread::sleep(Duration::from_millis(250));
        }
    }
}

fn fetch(bytes: u32) -> io::Result<()> {
    let peer: SocketAddr = PEER.parse().expect("a fixed address");
    let mut stream = TcpStream::connect_timeout(&peer, Duration::from_secs(10))?;
    stream.set_read_timeout(Some(Duration::from_secs(30)))?;
    write!(
        stream,
        "GET /cgi-bin/peer?bytes={bytes} HTTP/1.0\r\nHost: search.local\r\n\r\n"
    )?;
    io::copy(&mut stream, &mut io::sink())?;
    Ok(())
}
