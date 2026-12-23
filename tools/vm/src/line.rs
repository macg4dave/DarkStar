//! The telephone line between the player's computer and the hidden server. QEMU sends each network
//! packet over a loopback connection as a length and the packet. Packets pass only during a call,
//! and no faster than a modem. Nothing here reaches a real network.
use anyhow::{bail, ensure, Result};
use std::{
    collections::VecDeque,
    io::{ErrorKind, Read, Write},
    net::TcpStream,
    sync::{
        atomic::{AtomicU64, Ordering},
        mpsc::{self, Sender, TryRecvError},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};

/// The largest Ethernet packet without special options, with room for a tag.
const LARGEST: usize = 1600;
/// Packets that wait for the line. More are dropped, as a real modem does, and sent again later.
const WAITING: usize = 6 * 1024;

/// Takes whole packets out of a stream that arrives in any pieces.
#[derive(Default)]
struct Packets {
    data: Vec<u8>,
}
impl Packets {
    fn next(&mut self) -> Result<Option<Vec<u8>>> {
        let Some(head) = self.data.first_chunk::<4>() else {
            return Ok(None);
        };
        let length = u32::from_be_bytes(*head) as usize;
        ensure!((1..=LARGEST).contains(&length), "bad packet length");
        if self.data.len() < 4 + length {
            return Ok(None);
        }
        Ok(Some(self.data.drain(..4 + length).collect()))
    }
}

/// One direction of the line.
struct Lane {
    rate: f64,
    queue: VecDeque<Vec<u8>>,
    queued: usize,
    /// When the line has finished with the packet before.
    free: Instant,
}
impl Lane {
    fn new(kb: u32, now: Instant) -> Self {
        Self {
            rate: f64::from(kb) * 1024.0,
            queue: VecDeque::new(),
            queued: 0,
            free: now,
        }
    }
    fn push(&mut self, packet: Vec<u8>, now: Instant) {
        if self.queue.is_empty() {
            self.free = self.free.max(now);
        }
        if self.queued + packet.len() <= WAITING {
            self.queued += packet.len();
            self.queue.push_back(packet);
        }
    }
    /// The next packet, once the line has had time to carry it.
    fn pop(&mut self, now: Instant) -> Option<Vec<u8>> {
        let length = self.queue.front()?.len();
        let done = self.free + Duration::from_secs_f64(length as f64 / self.rate);
        if done > now {
            return None;
        }
        self.free = done;
        self.queued -= length;
        self.queue.pop_front()
    }
    /// Pass on what the line has carried, and add it to the count of packets.
    fn send(&mut self, to: &mut TcpStream, count: &AtomicU64) -> Result<()> {
        while let Some(packet) = self.pop(Instant::now()) {
            // A packet must not be cut short, so wait for a slow reader.
            to.set_nonblocking(false)?;
            to.set_write_timeout(Some(Duration::from_secs(5)))?;
            to.write_all(&packet)?;
            to.set_nonblocking(true)?;
            count.fetch_add(1, Ordering::Relaxed);
        }
        Ok(())
    }
    fn clear(&mut self) {
        self.queue.clear();
        self.queued = 0;
    }
}

/// The player's end of the line. It stays open between calls, so a packet is never cut in two.
pub struct Line {
    calls: Sender<Option<TcpStream>>,
    /// Packets that crossed from the player and to the player, for the lamps of the modem.
    carried: Arc<[AtomicU64; 2]>,
}
impl Line {
    pub fn new(player: TcpStream, kb: u32) -> Result<Self> {
        player.set_nonblocking(true)?;
        let (calls, changes) = mpsc::channel::<Option<TcpStream>>();
        let carried = Arc::new([AtomicU64::new(0), AtomicU64::new(0)]);
        let count = carried.clone();
        thread::spawn(move || {
            let [sent, received] = &*count;
            let mut player = End::new(player, kb);
            let mut server: Option<End> = None;
            loop {
                match changes.try_recv() {
                    Ok(call) => {
                        player.lane.clear();
                        server = call.map(|stream| End::new(stream, kb));
                    }
                    Err(TryRecvError::Empty) => {}
                    Err(TryRecvError::Disconnected) => return,
                }
                if player.receive().is_err() {
                    return;
                }
                match &mut server {
                    None => player.lane.clear(),
                    Some(end) => {
                        // The server can go away at any time. The player's computer runs on.
                        if end.receive().is_err()
                            || player.lane.send(&mut end.stream, sent).is_err()
                        {
                            server = None;
                        } else if end.lane.send(&mut player.stream, received).is_err() {
                            return;
                        }
                    }
                }
                thread::sleep(Duration::from_millis(5));
            }
        });
        Ok(Self { calls, carried })
    }
    pub fn connect(&self, server: TcpStream) -> Result<()> {
        server.set_nonblocking(true)?;
        self.calls.send(Some(server))?;
        Ok(())
    }
    pub fn hang_up(&self) {
        // Without the thread there is no call to end.
        let _ = self.calls.send(None);
    }
    /// Packets sent and received so far.
    pub fn carried(&self) -> (u64, u64) {
        let [sent, received] = &*self.carried;
        (
            sent.load(Ordering::Relaxed),
            received.load(Ordering::Relaxed),
        )
    }
}

/// One computer's connection, and the packets from it that wait to cross.
struct End {
    stream: TcpStream,
    packets: Packets,
    lane: Lane,
}
impl End {
    fn new(stream: TcpStream, kb: u32) -> Self {
        Self {
            stream,
            packets: Packets::default(),
            lane: Lane::new(kb, Instant::now()),
        }
    }
    fn receive(&mut self) -> Result<()> {
        let mut piece = [0; 4096];
        match self.stream.read(&mut piece) {
            Ok(0) => bail!("closed"),
            Ok(n) => self.packets.data.extend_from_slice(&piece[..n]),
            Err(e) if e.kind() == ErrorKind::WouldBlock => {}
            Err(e) => return Err(e.into()),
        }
        while let Some(packet) = self.packets.next()? {
            self.lane.push(packet, Instant::now());
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn packet(length: usize) -> Vec<u8> {
        let mut data = (length as u32).to_be_bytes().to_vec();
        data.resize(4 + length, 7);
        data
    }

    #[test]
    fn packets_survive_any_split() {
        let mut packets = Packets::default();
        let sent = [packet(60), packet(1514)];
        let mut got = Vec::new();
        for byte in sent.concat() {
            packets.data.push(byte);
            got.extend(packets.next().unwrap());
        }
        assert_eq!(got, sent);
    }

    #[test]
    fn impossible_lengths_are_refused() {
        for length in [0u32, 1601, u32::MAX] {
            let data = length.to_be_bytes().to_vec();
            assert!(Packets { data }.next().is_err());
        }
    }

    #[test]
    fn the_line_keeps_to_its_speed() {
        let start = Instant::now();
        let mut lane = Lane::new(5, start);
        for _ in 0..10 {
            lane.push(packet(1020), start);
        }
        let after = |ms| start + Duration::from_millis(ms);
        let mut sent = 0;
        for ms in (0..1000).step_by(5) {
            sent += usize::from(lane.pop(after(ms)).is_some());
        }
        // Five packets of 1 KB a second.
        assert!((4..=5).contains(&sent), "{sent} packets");
    }

    #[test]
    fn carried_packets_are_counted() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let mut to = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        let (mut from, _) = listener.accept().unwrap();
        let mut lane = Lane::new(1000, Instant::now());
        lane.push(packet(60), Instant::now());
        lane.push(packet(60), Instant::now());
        let count = AtomicU64::new(0);
        thread::sleep(Duration::from_millis(5));
        lane.send(&mut to, &count).unwrap();
        assert_eq!(count.load(Ordering::Relaxed), 2);
        let mut got = [0; 128];
        from.read_exact(&mut got).unwrap();
    }

    #[test]
    fn a_full_line_drops_packets() {
        let start = Instant::now();
        let mut lane = Lane::new(5, start);
        for _ in 0..100 {
            lane.push(packet(1020), start);
        }
        assert_eq!(lane.queue.len(), 6);
        lane.clear();
        assert_eq!((lane.queue.len(), lane.queued), (0, 0));
    }
}
