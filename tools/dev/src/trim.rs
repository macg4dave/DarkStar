//! Derive a smaller GLB by dropping named nodes and all but the listed animations.
use crate::process::publish;
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::PathBuf,
};

const MAGIC: u32 = 0x4654_6C67;
const JSON_CHUNK: u32 = 0x4E4F_534A;
const BINARY_CHUNK: u32 = 0x004E_4942;

#[derive(clap::Args)]
pub struct Args {
    source: PathBuf,
    output: PathBuf,
    /// Nodes that lose their mesh and skin
    #[arg(long, num_args = 0..)]
    drop: Vec<String>,
    /// Animations to keep
    #[arg(long, num_args = 0..)]
    keep: Vec<String>,
}

fn word(data: &[u8], at: usize) -> Result<u32> {
    let end = at.checked_add(4).context("GLB offset overflow")?;
    let bytes = data.get(at..end).context("truncated GLB")?;
    Ok(u32::from_le_bytes(bytes.try_into()?))
}

fn load(data: &[u8]) -> Result<(Value, &[u8])> {
    let total = usize::try_from(word(data, 8)?).context("GLB length overflow")?;
    ensure!(
        word(data, 0)? == MAGIC
            && word(data, 4)? == 2
            && total == data.len()
            && word(data, 16)? == JSON_CHUNK,
        "expected a GLB 2 file"
    );
    let json_len = usize::try_from(word(data, 12)?).context("GLB JSON length overflow")?;
    let end = 20usize.checked_add(json_len).context("GLB JSON overflow")?;
    let document: Value = serde_json::from_slice(data.get(20..end).context("truncated GLB")?)?;
    let buffers = document["buffers"].as_array();
    ensure!(
        buffers.is_some_and(|rows| rows.len() == 1 && rows[0].get("uri").is_none()),
        "expected one embedded buffer"
    );
    let bin_len = usize::try_from(word(data, end)?).context("GLB binary length overflow")?;
    let bin_type = end.checked_add(4).context("GLB binary offset overflow")?;
    ensure!(
        word(data, bin_type)? == BINARY_CHUNK,
        "expected GLB binary chunk"
    );
    let bin_start = end.checked_add(8).context("GLB binary start overflow")?;
    let bin_end = bin_start
        .checked_add(bin_len)
        .context("GLB binary end overflow")?;
    Ok((
        document,
        data.get(bin_start..bin_end).context("truncated GLB")?,
    ))
}

fn pack(document: &Value, binary: &[u8]) -> Vec<u8> {
    let mut text = document.to_string().into_bytes();
    text.resize(text.len().next_multiple_of(4), b' ');
    let size = 28 + text.len() + binary.len();
    let mut out = Vec::with_capacity(size);
    let words = |out: &mut Vec<u8>, values: &[u32]| {
        values
            .iter()
            .for_each(|value| out.extend(value.to_le_bytes()));
    };
    words(
        &mut out,
        &[MAGIC, 2, size as u32, text.len() as u32, JSON_CHUNK],
    );
    out.extend(text);
    words(&mut out, &[binary.len() as u32, BINARY_CHUNK]);
    out.extend(binary);
    out
}

fn rows<'a>(value: &'a mut Value, key: &str) -> impl Iterator<Item = &'a mut Value> {
    value
        .get_mut(key)
        .and_then(Value::as_array_mut)
        .into_iter()
        .flatten()
}

type Visit<'a> = &'a mut dyn FnMut(&mut Value);

fn mesh_references(document: &mut Value, visit: Visit) {
    rows(document, "nodes")
        .filter_map(|node| node.get_mut("mesh"))
        .for_each(visit);
}

fn accessor_references(document: &mut Value, visit: Visit) {
    for mesh in rows(document, "meshes") {
        for part in rows(mesh, "primitives") {
            let attributes = part.get_mut("attributes").and_then(Value::as_object_mut);
            attributes
                .into_iter()
                .flat_map(|all| all.values_mut())
                .for_each(&mut *visit);
            part.get_mut("indices").into_iter().for_each(&mut *visit);
        }
    }
    for skin in rows(document, "skins") {
        skin.get_mut("inverseBindMatrices")
            .into_iter()
            .for_each(&mut *visit);
    }
    for animation in rows(document, "animations") {
        for sampler in rows(animation, "samplers") {
            for key in ["input", "output"] {
                sampler.get_mut(key).into_iter().for_each(&mut *visit);
            }
        }
    }
}

fn view_references(document: &mut Value, visit: Visit) {
    for key in ["accessors", "images"] {
        rows(document, key)
            .filter_map(|row| row.get_mut("bufferView"))
            .for_each(&mut *visit);
    }
}

/// Keep the referenced entries of a top-level list and renumber the references.
fn compact(document: &mut Value, key: &str, references: fn(&mut Value, Visit)) -> Result<()> {
    let mut used = BTreeSet::new();
    let mut valid = true;
    references(document, &mut |value| match value.as_u64() {
        Some(index) => {
            used.insert(index);
        }
        None => valid = false,
    });
    let list = document.get_mut(key).and_then(Value::as_array_mut);
    let list = list.with_context(|| format!("no {key}"))?;
    let kept: Option<Vec<Value>> = used
        .iter()
        .map(|index| list.get(*index as usize).cloned())
        .collect();
    ensure!(valid, "invalid reference to {key}");
    *list = kept.with_context(|| format!("invalid reference to {key}"))?;
    let indices: BTreeMap<u64, usize> = used.into_iter().zip(0..).collect();
    references(document, &mut |value| {
        if let Some(index) = value.as_u64().and_then(|old| indices.get(&old)) {
            *value = json!(index);
        }
    });
    Ok(())
}

fn named(value: &Value, names: &[String]) -> bool {
    value["name"]
        .as_str()
        .is_some_and(|name| names.iter().any(|other| other == name))
}

fn trim(document: &mut Value, binary: &[u8], drop: &[String], keep: &[String]) -> Result<Vec<u8>> {
    for (key, names) in [("nodes", drop), ("animations", keep)] {
        let list = document[key]
            .as_array()
            .with_context(|| format!("no {key}"))?;
        for name in names {
            ensure!(
                list.iter().any(|row| row["name"] == **name),
                "not found: {name}"
            );
        }
    }
    // Dropped nodes become empty attachment points, so bone and node indices stay valid.
    for node in rows(document, "nodes").filter(|node| named(node, drop)) {
        if let Some(node) = node.as_object_mut() {
            node.shift_remove("mesh");
            node.shift_remove("skin");
        }
    }
    if let Some(animations) = document["animations"].as_array_mut() {
        animations.retain(|animation| named(animation, keep));
    }
    compact(document, "meshes", mesh_references)?;
    for mesh in rows(document, "meshes") {
        for part in rows(mesh, "primitives") {
            if part.get("targets").is_some() || part.get("extensions").is_some() {
                bail!("morph targets and compressed meshes are unsupported");
            }
        }
    }
    compact(document, "accessors", accessor_references)?;
    let sparse = rows(document, "accessors").any(|row| row.get("sparse").is_some());
    ensure!(!sparse, "sparse accessors are unsupported");
    compact(document, "bufferViews", view_references)?;
    let mut out: Vec<u8> = Vec::new();
    for view in rows(document, "bufferViews") {
        let start = usize::try_from(view["byteOffset"].as_u64().unwrap_or(0))
            .context("bufferView byteOffset overflow")?;
        let length = usize::try_from(view["byteLength"].as_u64().context("no byteLength")?)
            .context("bufferView byteLength overflow")?;
        let end = start
            .checked_add(length)
            .context("bufferView range overflow")?;
        out.resize(out.len().next_multiple_of(4), 0);
        view["byteOffset"] = json!(out.len());
        out.extend(binary.get(start..end).context("truncated buffer")?);
    }
    out.resize(out.len().next_multiple_of(4), 0);
    document["buffers"] = json!([{"byteLength": out.len()}]);
    Ok(out)
}

pub fn main(args: &Args) -> Result<()> {
    let data = fs::read(&args.source)?;
    let (mut document, binary) = load(&data)?;
    let binary = trim(&mut document, binary, &args.drop, &args.keep)?;
    let output = pack(&document, &binary);
    publish(&args.output, &output)?;
    println!("TRIMMED {} {}", args.output.display(), output.len());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drops_nodes_and_animations() {
        let sampler = |index: u32| json!([{"input": index, "output": index}]);
        let part = |index: u32| json!({"primitives": [{"attributes": {"POSITION": index}}]});
        let mut document = json!({
            "nodes": [{"name": "Knife", "mesh": 0}, {"name": "Body", "mesh": 1}],
            "meshes": [part(0), part(1)],
            "animations": [{"name": "Run", "samplers": sampler(2)},
                           {"name": "Idle", "samplers": sampler(3)}],
            "accessors": [{"bufferView": 0}, {"bufferView": 1}, {"bufferView": 2}, {"bufferView": 3}],
            "bufferViews": [{"byteOffset": 0, "byteLength": 1}, {"byteOffset": 1, "byteLength": 2},
                            {"byteOffset": 3, "byteLength": 1}, {"byteOffset": 4, "byteLength": 4}],
            "buffers": [{"byteLength": 8}]
        });
        let data = pack(&document, b"abbcdddd");
        let (mut loaded, binary) = load(&data).unwrap();
        assert_eq!((&loaded, binary), (&document, &b"abbcdddd"[..]));
        let missing = trim(&mut document, binary, &["Hat".into()], &[]).unwrap_err();
        assert!(missing.to_string().contains("Hat"));
        let out = trim(&mut loaded, binary, &["Knife".into()], &["Idle".into()]).unwrap();
        assert_eq!(out, b"bb\0\0dddd");
        assert_eq!(
            loaded["nodes"],
            json!([{"name": "Knife"}, {"name": "Body", "mesh": 0}])
        );
        assert_eq!(loaded["meshes"], json!([part(0)]));
        assert_eq!(
            loaded["animations"],
            json!([{"name": "Idle", "samplers": sampler(1)}])
        );
        assert_eq!(
            loaded["bufferViews"][1],
            json!({"byteOffset": 4, "byteLength": 4})
        );
    }
}
