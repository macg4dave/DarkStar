//! Exercise the isolated runtime fixture over GoPeak stdio.
use crate::process::tools_home;
use anyhow::{bail, ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use std::{
    env, fs,
    io::{BufRead, BufReader, Write},
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
    thread::sleep,
    time::Duration,
};

struct Server {
    child: Child,
    input: ChildStdin,
    output: BufReader<ChildStdout>,
    id: u64,
}

impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// The DarkStarTools installation, otherwise the Codex stdio configuration.
fn server_command() -> Result<Command> {
    let home = tools_home();
    let bun = home.join("node_modules/@oven/bun-windows-x64/bin/bun.exe");
    let cli = home.join("node_modules/gopeak/build/cli.js");
    if bun.exists() && cli.exists() {
        let mut command = Command::new(bun);
        command.arg(cli);
        if env::var_os("GODOT_PATH").is_none() {
            command.env("GODOT_PATH", home.join("godot.exe"));
        }
        return Ok(command);
    }
    let user = env::home_dir().context("no home folder")?;
    let text = fs::read_to_string(user.join(".codex/config.toml"))
        .context("no GoPeak installation or Codex configuration")?;
    let config: toml::Table = text.parse()?;
    let server = config
        .get("mcp_servers")
        .and_then(|servers| servers.get("darkstar_godot"))
        .context("darkstar_godot is not configured")?;
    let program = server.get("command").and_then(toml::Value::as_str);
    let mut command = Command::new(program.context("no MCP command")?);
    let args = server.get("args").and_then(toml::Value::as_array);
    command.args(args.into_iter().flatten().filter_map(toml::Value::as_str));
    let values = server.get("env").and_then(toml::Value::as_table);
    for (key, value) in values.into_iter().flatten() {
        command.env(key, value.as_str().context("expected text in MCP env")?);
    }
    Ok(command)
}

impl Server {
    fn start() -> Result<Self> {
        let mut child = server_command()?
            .env("GODOT_BRIDGE_PORT", "16505")
            .env("GOPEAK_TOOL_PROFILE", "full")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let input = child.stdin.take().context("no MCP input")?;
        let output = BufReader::new(child.stdout.take().context("no MCP output")?);
        let mut server = Self {
            child,
            input,
            output,
            id: 0,
        };
        server.rpc(
            "initialize",
            json!({"protocolVersion": "2025-06-18", "capabilities": {},
                   "clientInfo": {"name": "probe", "version": "1"}}),
        )?;
        server
            .send(json!({"jsonrpc": "2.0", "method": "notifications/initialized", "params": {}}))?;
        Ok(server)
    }

    fn send(&mut self, message: Value) -> Result<()> {
        writeln!(self.input, "{message}")?;
        Ok(self.input.flush()?)
    }

    fn rpc(&mut self, method: &str, params: Value) -> Result<Value> {
        self.id += 1;
        let id = self.id;
        self.send(json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params}))?;
        let mut line = String::new();
        while self.output.read_line(&mut line)? > 0 {
            let mut data: Value = serde_json::from_str(&line)?;
            if data["id"] == id {
                ensure!(data.get("result").is_some(), "{method}: {}", data["error"]);
                return Ok(data["result"].take());
            }
            line.clear();
        }
        bail!("MCP disconnected")
    }

    /// The last content item of a tool result.
    fn call(&mut self, name: &str, args: Value) -> Result<Value> {
        let mut result = self.rpc("tools/call", json!({"name": name, "arguments": args}))?;
        println!("{name}");
        ensure!(result["isError"] != true, "{name}: {result}");
        let content = result["content"].as_array_mut().and_then(Vec::pop);
        content.with_context(|| format!("{name} returned nothing"))
    }

    fn text(&mut self, name: &str, args: Value) -> Result<String> {
        let content = self.call(name, args)?;
        let text = content["text"].as_str();
        Ok(text
            .with_context(|| format!("{name} returned no text"))?
            .to_owned())
    }

    fn exercise(&mut self, project: &Value, visual: bool) -> Result<()> {
        sleep(Duration::from_secs(if visual { 4 } else { 1 }));
        let before = self.text("inspect-runtime-tree", project.clone())?;
        ensure!(before.contains("\"/root/Probe\""), "Probe was not ready");
        if visual {
            let size = json!({"width": 480, "height": 270, "format": "png"});
            let shot = self.call("capture-screenshot", size)?;
            ensure!(shot["type"] == "image", "Expected PNG");
            let data = shot["data"].as_str().context("Expected PNG")?;
            crate::process::publish(
                std::path::Path::new(".local/probe.png"),
                &STANDARD.decode(data)?,
            )?;
        }
        for pressed in [true, false] {
            self.call(
                "inject-key",
                json!({"keycode": "Space", "pressed": pressed}),
            )?;
        }
        sleep(Duration::from_millis(400));
        let after = self.text("inspect-runtime-tree", project.clone())?;
        ensure!(
            after.contains("\"/root/InputConfirmed\""),
            "Space did not change the probe"
        );
        let metrics: Value =
            serde_json::from_str(&self.text("get-runtime-metrics", project.clone())?)?;
        for key in ["fps", "frame_time", "object_orphan_node_count"] {
            let value = metrics["data"]
                .get(key)
                .with_context(|| format!("no metric {key}"))?;
            println!("{key} {value}");
        }
        let log = self.text("get-debug-output", json!({}))?;
        ensure!(
            log.contains("INPUT_OK") && log.contains("IMPORT_OK") && !log.contains("ERROR:"),
            "{}",
            log.chars().take(800).collect::<String>()
        );
        Ok(())
    }
}

pub fn main(visual: bool) -> Result<()> {
    let project = json!({"projectPath": env::current_dir()?});
    let mut server = Server::start()?;
    let mut scene = project.clone();
    scene["scene"] = json!("res://tests/probe.tscn");
    scene["headless"] = json!(!visual);
    server.call("run-project", scene)?;
    let outcome = server.exercise(&project, visual);
    let stopped = server.call("stop-project", json!({}));
    outcome?;
    stopped?;
    println!("MCP_OK");
    Ok(())
}
