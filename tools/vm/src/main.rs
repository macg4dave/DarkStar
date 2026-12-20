mod host;
mod line;
mod machine;
mod media;
mod server;
mod storage;
use anyhow::{bail, ensure, Context, Result};
use serde::Deserialize;
use serde_json::json;
use std::io::Write;
use std::{
    collections::HashSet,
    io::{self, BufRead},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};
use vnc::{client::Event, Rect};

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
    let dep = storage::verify(&profile)?;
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
    let outcome = serve(&mut vm, &mut display, &hw, &profile, start);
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

/// QEMU finds most keys by their symbol. Backslash and bar are each on two keys of a UK layout, so
/// it can choose the wrong one or leave the right one held. That key goes by its position.
fn send_key(
    vm: &mut machine::Machine,
    display: &mut vnc::Client,
    down: bool,
    code: u32,
) -> Result<()> {
    if code == EXTRA_KEY {
        let key = json!({"type":"qcode","data":"less"});
        let event = json!({"type":"key","data":{"down":down,"key":key}});
        vm.call("input-send-event", json!({"events":[event]}))?;
    } else {
        display.send_key_event(down, code)?;
    }
    Ok(())
}

fn serve(
    vm: &mut machine::Machine,
    display: &mut vnc::Client,
    hw: &Hardware,
    profile: &storage::Profile,
    start: Instant,
) -> Result<End> {
    let (tx, rx) = mpsc::sync_channel(128);
    thread::spawn(move || {
        for line in io::stdin().lock().lines().map_while(Result::ok) {
            if tx.send(line).is_err() {
                return;
            }
        }
    });
    let mut drives = media::Drives::new(profile.speed);
    let mut held = HashSet::new();
    let mut pointer = (0, 0);
    let mut pixels = Vec::new();
    let mut pending = false;
    let mut dirty = false;
    let mut want = false;
    let mut next = Instant::now();
    let mut poll = next;
    let mut serial = String::new();
    let mut frames = 0u64;
    let mut bytes = 0u64;
    let mut used = machine::Operations::default();
    loop {
        if let Some(exit) = vm.process.try_wait()? {
            ensure!(exit.success(), "QEMU exited {exit}");
            return Ok(End::SwitchedOff);
        }
        if Instant::now() >= poll {
            let chunk = vm.call("ringbuf-read", json!({"device":"events","size":8192}))?;
            serial.push_str(chunk.as_str().unwrap_or_default());
            while let Some(end) = serial.find('\n') {
                let line = serial[..end].trim();
                if line == "ATRIUM_TEST media_ready" && profile.stations == ["home"] {
                    drives.ready(vm)?;
                }
                if line == "ATRIUM_OPEN" {
                    println!("{{\"door\":true}}")
                }
                if line.starts_with("ATRIUM_TEST ") {
                    println!("{}", json!({"guest":line}))
                }
                serial.drain(..=end);
            }
            if serial.len() > 1024 {
                serial.clear()
            }
            if let Some(modem) = vm.modem.as_mut() {
                match modem.answered() {
                    Ok(true) => media::notify(vm, "online")?,
                    Ok(false) => {}
                    Err(reason) => {
                        modem.dial(0)?;
                        println!("{}", json!({"no_answer":format!("{reason:#}")}));
                    }
                }
            }
            let now = vm.operations()?;
            if now != used {
                println!("{}", json!(now));
                used = now;
            }
            poll = Instant::now() + Duration::from_millis(200);
        }
        while let Some(ev) = display.poll_event() {
            let (w, h) = display.size();
            ensure!(w <= 2048 && h <= 1536, "display too large");
            match ev {
                Event::Resize(..) => {
                    pixels.clear();
                    dirty = false
                }
                Event::Disconnected(e) => bail!("VNC lost {e:?}"),
                Event::PutPixels(r, data) => {
                    pixels.resize(w as usize * h as usize * 3, 0);
                    ensure!(
                        r.left as usize + r.width as usize <= w as usize
                            && r.top as usize + r.height as usize <= h as usize
                            && r.width > 0,
                        "bad rectangle"
                    );
                    for (y, row) in data.chunks_exact(r.width as usize * 4).enumerate() {
                        let offset = ((r.top as usize + y) * w as usize + r.left as usize) * 3;
                        for (dst, src) in pixels[offset..]
                            .as_chunks_mut::<3>()
                            .0
                            .iter_mut()
                            .zip(row.as_chunks::<4>().0)
                        {
                            dst.copy_from_slice(&[src[2], src[1], src[0]])
                        }
                    }
                    dirty = true;
                }
                Event::EndOfFrame => pending = false,
                _ => (),
            }
        }
        // Pace only the requests. A finished picture leaves at once.
        if want && !pending && (dirty || Instant::now() >= next) {
            let (w, h) = display.size();
            if dirty {
                bytes += pixels.len() as u64;
                frames += 1;
                println!("{{\"w\":{w},\"h\":{h}}}");
                io::stdout().write_all(&pixels)?;
                io::stdout().flush()?;
                dirty = false;
                want = false;
            } else {
                display.request_update(
                    Rect {
                        left: 0,
                        top: 0,
                        width: w,
                        height: h,
                    },
                    !pixels.is_empty(),
                )?;
                pending = true;
                next = Instant::now() + Duration::from_millis(1000 / hw.fps as u64);
            }
        }
        let line = match rx.recv_timeout(Duration::from_millis(2)) {
            Ok(v) => v,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => return Ok(End::Asked),
        };
        let Ok(cmd) = serde_json::from_str::<Request>(&line) else {
            println!("{{\"error\":\"invalid request\"}}");
            continue;
        };
        match cmd {
            Request::Frame {} => want = true,
            Request::Media { drive, number } => {
                ensure!(profile.stations == ["home"], "no removable drives");
                if let Some(reason) = drives.change(vm, drive, number)? {
                    println!("{}", json!({"unreadable":reason}));
                }
            }
            Request::Call { number } => {
                let modem = vm.modem.as_mut().context("no modem")?;
                if let Err(reason) = modem.dial(number) {
                    println!("{}", json!({"no_answer":format!("{reason:#}")}));
                }
                if number == 0 {
                    media::notify(vm, "offline")?;
                }
            }
            Request::Release {} => {
                for k in held.drain() {
                    send_key(vm, display, false, k)?;
                }
                display.send_pointer_event(0, pointer.0, pointer.1)?
            }
            Request::Key { code, down } => {
                if down {
                    held.insert(code);
                } else {
                    held.remove(&code);
                }
                send_key(vm, display, down, code)?
            }
            Request::Pointer { x, y, buttons } => {
                let (w, h) = display.size();
                pointer = (x.min(w - 1), y.min(h - 1));
                display.send_pointer_event(buttons & 31, pointer.0, pointer.1)?
            }
            Request::Off {} => return Ok(End::Asked),
            _ => {
                let name = match cmd {
                    Request::Pause {} => "stop",
                    Request::Resume {} => "cont",
                    Request::Restart {} => "system_reset",
                    Request::Shutdown {} => "system_powerdown",
                    _ => "query-status",
                };
                let result = vm.call(name, json!({}))?;
                println!(
                    "{}",
                    json!({"result":result,"frames":frames,"bytes":bytes,"held":held.len(),"display":display.size(),"elapsed_ms":start.elapsed().as_millis()})
                )
            }
        }
    }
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
