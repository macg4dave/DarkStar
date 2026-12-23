mod host;
mod line;
mod machine;
mod media;
mod printer;
mod screen;
mod server;
mod storage;
use anyhow::{ensure, Context, Result};
use serde::Deserialize;
use serde_json::json;
use std::{
    collections::HashSet,
    io::{self, BufRead},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

#[derive(Deserialize, serde::Serialize)]
#[serde(deny_unknown_fields)]
struct Hardware {
    model: String,
    arch: String,
    ram: u32,
    cores: u32,
    fps: u32,
    image: String,
    devices: Vec<String>,
    width: u16,
    height: u16,
}
impl Hardware {
    fn validate(&self) -> Result<()> {
        ensure!(
            self.arch == "x86_64"
                && (512..=1536).contains(&self.ram)
                && (1..=2).contains(&self.cores)
                && (1..=60).contains(&self.fps)
                && self.image == "base.qcow2"
                && self.devices == ["VGA", "virtio-tablet-pci"]
                && self.width == 1024
                && self.height == 768,
            "unsupported hardware"
        );
        Ok(())
    }
}
// Empty braces matter: serde ignores unknown fields on plain unit variants.
#[derive(Deserialize, Debug)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Request {
    Key {
        code: u32,
        down: bool,
    },
    Pointer {
        x: u16,
        y: u16,
        buttons: u8,
    },
    Release {},
    Pause {},
    Resume {},
    Restart {},
    Shutdown {},
    Off {},
    Status {},
    Frame {},
    Media {
        drive: media::Drive,
        number: u8,
    },
    /// The printer in the room can take one page.
    Paper {},
    /// Call a numbered set of sites. Zero hangs up.
    Call {
        number: u8,
    },
}
fn main() {
    if let Err(e) = run() {
        println!("{}", json!({"error":format!("{e:#}")}));
        std::process::exit(1)
    }
}
fn run() -> Result<()> {
    host::contain()?;
    let start = Instant::now();
    let mut args = std::env::args().skip(1).peekable();
    let images = match args.next_if(|a| a == "--images") {
        Some(_) => args.next().map(Into::into),
        None => std::env::var_os("DARKVM_HOME"),
    };
    let id = args.next().unwrap_or_default();
    let hw: Hardware = serde_json::from_str(include_str!("../hardware.json"))?;
    hw.validate()?;
    std::env::set_current_dir(images.unwrap_or_else(|| ".local/vm".into()))?;
    let profile = storage::Profile::load()?;
    let dep = profile.verify()?;
    if matches!(id.as_str(), "seal" | "restore") {
        let key = args.next();
        ensure!(
            (id == "restore") == key.is_some(),
            "expected seal or restore KEY"
        );
        let token = storage::branch(&profile, &dep, key.as_deref())?;
        println!(
            "{}",
            json!({"checkpoint":token,"dependency":dep,"ms":start.elapsed().as_millis()})
        );
        return Ok(());
    }
    let _lock = profile.lock(&id)?;
    let file = storage::disk(&profile, &id, &dep)?;
    let (mut vm, mut display) = machine::Machine::boot(&file, &hw, &profile)?;
    println!(
        "{}",
        json!({"version":1,"id":id,"pid":vm.process.id(),"hardware":hw,"disk":file,"startup_ms":start.elapsed().as_millis(),"format":format!("{:?}",display.format())})
    );
    let mut session = Session {
        screen: screen::Screen::new(&mut display, hw.fps),
        vm: &mut vm,
        drives: media::Drives::new(profile.speed),
        profile: &profile,
        start,
        held: HashSet::new(),
        pointer: (0, 0),
        serial: String::new(),
        used: machine::Operations::default(),
    };
    let outcome = session.serve();
    if settle(outcome, || vm.switched_off())? == End::SwitchedOff {
        println!("{{\"stopped\":true}}");
        return Ok(());
    }
    vm.call("quit", json!({}))?;
    Ok(())
}

/// Why a computer stopped without a fault.
#[derive(Debug, PartialEq, Eq)]
enum End {
    /// The guest switched itself off.
    SwitchedOff,
    /// The game asked for it, or went away.
    Asked,
}

/// Any request can fail because the guest switched itself off a moment earlier. That is no fault.
fn settle(outcome: Result<End>, switched_off: impl FnOnce() -> bool) -> Result<End> {
    match outcome {
        Err(_) if switched_off() => Ok(End::SwitchedOff),
        other => other,
    }
}

/// The key left of Z on a European keyboard.
const EXTRA_KEY: u32 = 0x5c;

/// One running computer and the game's side of it.
struct Session<'a> {
    vm: &'a mut machine::Machine,
    screen: screen::Screen<'a>,
    profile: &'a storage::Profile,
    start: Instant,
    drives: media::Drives,
    held: HashSet<u32>,
    pointer: (u16, u16),
    serial: String,
    used: machine::Operations,
}

impl Session<'_> {
    fn serve(&mut self) -> Result<End> {
        let (tx, rx) = mpsc::sync_channel(128);
        thread::spawn(move || {
            for line in io::stdin().lock().lines().map_while(Result::ok) {
                if tx.send(line).is_err() {
                    return;
                }
            }
        });
        let mut poll = Instant::now();
        loop {
            if let Some(exit) = self.vm.process.try_wait()? {
                ensure!(exit.success(), "QEMU exited {exit}");
                return Ok(End::SwitchedOff);
            }
            if Instant::now() >= poll {
                self.listen()?;
                self.report()?;
                poll = Instant::now() + Duration::from_millis(200);
            }
            if let Some(printer) = self.vm.printer.as_mut() {
                printer.serve()?;
            }
            self.screen.read()?;
            self.screen.show()?;
            let line = match rx.recv_timeout(Duration::from_millis(2)) {
                Ok(line) => line,
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(_) => return Ok(End::Asked),
            };
            match serde_json::from_str(&line) {
                Ok(Request::Off {}) => return Ok(End::Asked),
                Ok(request) => self.obey(request)?,
                Err(_) => println!("{{\"error\":\"invalid request\"}}"),
            }
        }
    }

    /// Read what the guest wrote on its serial line.
    fn listen(&mut self) -> Result<()> {
        let query = json!({"device":"events","size":8192});
        let chunk = self.vm.call("ringbuf-read", query)?;
        self.serial.push_str(chunk.as_str().unwrap_or_default());
        while let Some(end) = self.serial.find('\n') {
            let line = self.serial[..end].trim();
            if line == "ATRIUM_TEST media_ready" && self.profile.home() {
                self.drives.ready(self.vm)?;
            }
            if line == "ATRIUM_OPEN" {
                println!("{{\"door\":true}}")
            }
            if line.starts_with("ATRIUM_TEST ") {
                println!("{}", json!({"guest":line}))
            }
            self.serial.drain(..=end);
        }
        if self.serial.len() > 1024 {
            self.serial.clear()
        }
        Ok(())
    }

    /// Tell the game what the modem and the drives did.
    fn report(&mut self) -> Result<()> {
        if let Some(modem) = self.vm.modem.as_mut() {
            match modem.answered() {
                Ok(true) => media::notify(self.vm, "online")?,
                Ok(false) => {}
                Err(reason) => {
                    modem.dial(0)?;
                    no_answer(&reason);
                }
            }
        }
        let now = self.vm.operations()?;
        if now != self.used {
            println!("{}", json!(now));
            self.used = now;
        }
        Ok(())
    }

    fn obey(&mut self, request: Request) -> Result<()> {
        let name = match request {
            Request::Frame {} => {
                self.screen.want = true;
                return Ok(());
            }
            Request::Media { drive, number } => {
                ensure!(self.profile.home(), "no removable drives");
                if let Some(reason) = self.drives.change(self.vm, drive, number)? {
                    println!("{}", json!({"unreadable":reason}));
                }
                return Ok(());
            }
            Request::Paper {} => {
                self.vm.printer.as_mut().context("no printer")?.feed();
                return Ok(());
            }
            Request::Call { number } => {
                let modem = self.vm.modem.as_mut().context("no modem")?;
                if let Err(reason) = modem.dial(number) {
                    no_answer(&reason);
                }
                if number == 0 {
                    media::notify(self.vm, "offline")?;
                }
                return Ok(());
            }
            Request::Release {} => {
                for key in std::mem::take(&mut self.held) {
                    self.send_key(false, key)?;
                }
                return self.point(0);
            }
            Request::Key { code, down } => {
                if down {
                    self.held.insert(code);
                } else {
                    self.held.remove(&code);
                }
                return self.send_key(down, code);
            }
            Request::Pointer { x, y, buttons } => {
                let (w, h) = self.screen.display.size();
                self.pointer = (x.min(w - 1), y.min(h - 1));
                return self.point(buttons & 31);
            }
            Request::Pause {} => "stop",
            Request::Resume {} => "cont",
            Request::Restart {} => "system_reset",
            Request::Shutdown {} => "system_powerdown",
            Request::Status {} | Request::Off {} => "query-status",
        };
        let result = self.vm.call(name, json!({}))?;
        println!(
            "{}",
            json!({"result":result,"frames":self.screen.frames,"bytes":self.screen.bytes,"held":self.held.len(),"display":self.screen.display.size(),"elapsed_ms":self.start.elapsed().as_millis()})
        );
        Ok(())
    }

    fn point(&mut self, buttons: u8) -> Result<()> {
        let (x, y) = self.pointer;
        Ok(self.screen.display.send_pointer_event(buttons, x, y)?)
    }

    /// QEMU finds most keys by their symbol. Backslash and bar are each on two keys of a UK
    /// layout, so it can choose the wrong one or leave the right one held. That key goes by its
    /// position.
    fn send_key(&mut self, down: bool, code: u32) -> Result<()> {
        if code == EXTRA_KEY {
            let key = json!({"type":"qcode","data":"less"});
            let event = json!({"type":"key","data":{"down":down,"key":key}});
            self.vm
                .call("input-send-event", json!({"events":[event]}))?;
        } else {
            self.screen.display.send_key_event(down, code)?;
        }
        Ok(())
    }
}

fn no_answer(reason: &anyhow::Error) {
    println!("{}", json!({"no_answer":format!("{reason:#}")}));
}

#[cfg(test)]
mod tests {
    use super::*;
    fn hardware() -> serde_json::Value {
        serde_json::from_str(include_str!("../hardware.json")).unwrap()
    }
    fn accepts(key: &str, value: serde_json::Value) -> bool {
        let mut raw = hardware();
        raw[key] = value;
        serde_json::from_value::<Hardware>(raw).is_ok_and(|hw| hw.validate().is_ok())
    }
    #[test]
    fn hardware_limits() {
        assert!(accepts("ram", json!(512)));
        assert!(!accepts("ram", json!(1537)));
        assert!(!accepts("cores", json!(3)));
        assert!(!accepts("fps", json!(0)));
        assert!(!accepts("image", json!("../other.qcow2")));
        assert!(!accepts(
            "devices",
            json!(["VGA", "virtio-tablet-pci", "e1000"])
        ));
        assert!(!accepts("network", json!("user")));
    }
    #[test]
    fn switching_off_is_not_a_fault() {
        let lost = || Err(anyhow::anyhow!("channel closed"));
        assert_eq!(settle(lost(), || true).unwrap(), End::SwitchedOff);
        assert!(settle(lost(), || false).is_err());
        assert_eq!(settle(Ok(End::Asked), || true).unwrap(), End::Asked);
    }
    #[test]
    fn requests_are_strict() {
        let parse = |line: &str| serde_json::from_str::<Request>(line);
        assert!(matches!(
            parse(r#"{"op":"key","code":65,"down":true}"#),
            Ok(Request::Key {
                code: 65,
                down: true
            })
        ));
        assert!(matches!(parse(r#"{"op":"off"}"#), Ok(Request::Off {})));
        for line in [
            r#"{"op":"media","drive":"../disk","number":1}"#,
            r#"{"op":"media","drive":"cd","number":256}"#,
            r#"{"op":"media","drive":"cd","number":1,"path":"host"}"#,
            r#"{"op":"quit"}"#,
            r#"{"op":"key","code":65}"#,
            r#"{"op":"key","code":65,"down":true,"x":1}"#,
            r#"{"op":"pointer","x":-1,"y":0,"buttons":0}"#,
            r#"{"op":"pause","x":1}"#,
            "ATRIUM_OPEN",
        ] {
            assert!(parse(line).is_err(), "accepted {line}");
        }
    }
}
