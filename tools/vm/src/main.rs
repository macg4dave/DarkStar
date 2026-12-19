mod host;
mod machine;
mod storage;
use anyhow::{bail, ensure, Result};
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
                && (1..=30).contains(&self.fps)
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
    Key { code: u32, down: bool },
    Pointer { x: u16, y: u16, buttons: u8 },
    Release {},
    Pause {},
    Resume {},
    Restart {},
    Shutdown {},
    Off {},
    Status {},
    Frame {},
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
    let id = std::env::args().nth(1).unwrap_or_default();
    let hw: Hardware = serde_json::from_str(include_str!("../hardware.json"))?;
    hw.validate()?;
    std::env::set_current_dir(
        std::env::var_os("DARKVM_HOME").unwrap_or_else(|| ".local/vm".into()),
    )?;
    let dep = storage::verify()?;
    if matches!(id.as_str(), "seal" | "restore") {
        let key = std::env::args().nth(2);
        ensure!(
            (id == "restore") == key.is_some(),
            "expected seal or restore KEY"
        );
        let token = storage::branch(&dep, key.as_deref())?;
        println!(
            "{}",
            json!({"checkpoint":token,"dependency":dep,"ms":start.elapsed().as_millis()})
        );
        return Ok(());
    }
    let _lock = storage::lock(&id)?;
    let file = storage::head(&id, &dep)?;
    let (mut vm, mut display) = machine::Machine::boot(&file, hw.ram, hw.cores)?;
    println!(
        "{}",
        json!({"version":1,"id":id,"pid":vm.process.id(),"hardware":hw,"disk":file,"startup_ms":start.elapsed().as_millis(),"format":format!("{:?}",display.format())})
    );
    let (tx, rx) = mpsc::sync_channel(128);
    thread::spawn(move || {
        for line in io::stdin().lock().lines().map_while(Result::ok) {
            if tx.send(line).is_err() {
                return;
            }
        }
    });
    let mut held = HashSet::new();
    let mut pixels = Vec::new();
    let mut pending = false;
    let mut dirty = false;
    let mut want = false;
    let mut next = Instant::now();
    let mut poll = next;
    let mut serial = String::new();
    let mut frames = 0u64;
    let mut bytes = 0u64;
    loop {
        if let Some(exit) = vm.process.try_wait()? {
            bail!("QEMU exited {exit}")
        }
        if Instant::now() >= poll {
            let chunk = vm.call("ringbuf-read", json!({"device":"events","size":8192}))?;
            serial.push_str(chunk.as_str().unwrap_or_default());
            while let Some(end) = serial.find('\n') {
                let line = serial[..end].trim();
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
            poll = Instant::now() + Duration::from_millis(400);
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
        if want && !pending && Instant::now() >= next {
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
            }
            next = Instant::now() + Duration::from_millis(1000 / hw.fps as u64);
        }
        let line = match rx.recv_timeout(Duration::from_millis(5)) {
            Ok(v) => v,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => break,
        };
        let Ok(cmd) = serde_json::from_str::<Request>(&line) else {
            println!("{{\"error\":\"invalid request\"}}");
            continue;
        };
        match cmd {
            Request::Frame {} => want = true,
            Request::Release {} => {
                for k in held.drain() {
                    display.send_key_event(false, k)?
                }
                display.send_pointer_event(0, 0, 0)?
            }
            Request::Key { code, down } => {
                if down {
                    held.insert(code);
                } else {
                    held.remove(&code);
                }
                display.send_key_event(down, code)?
            }
            Request::Pointer { x, y, buttons } => {
                let (w, h) = display.size();
                display.send_pointer_event(buttons & 31, x.min(w - 1), y.min(h - 1))?
            }
            Request::Off {} => break,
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
    vm.call("quit", json!({}))?;
    Ok(())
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
