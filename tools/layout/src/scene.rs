use super::*;
type V = [f64; 3];
type Library = BTreeMap<String, Item>;

#[derive(Clone, Copy, Debug)]
struct Bounds {
    min: V,
    max: V,
}
impl Bounds {
    fn centered(c: V, size: V) -> Self {
        Self {
            min: std::array::from_fn(|i| c[i] - size[i] / 2.),
            max: std::array::from_fn(|i| c[i] + size[i] / 2.),
        }
    }
    fn size(self) -> V {
        std::array::from_fn(|i| self.max[i] - self.min[i])
    }
    fn merge(self, b: Self) -> Self {
        Self {
            min: std::array::from_fn(|i| self.min[i].min(b.min[i])),
            max: std::array::from_fn(|i| self.max[i].max(b.max[i])),
        }
    }
    fn overlaps(self, b: Self) -> bool {
        (0..3).all(|i| self.min[i] < b.max[i] - 0.001 && b.min[i] < self.max[i] - 0.001)
    }
    fn turn(self, yaw: i32) -> Self {
        let mut b = self;
        for _ in 0..yaw.rem_euclid(360) / 90 {
            b = Self {
                min: [b.min[2], b.min[1], -b.max[0]],
                max: [b.max[2], b.max[1], -b.min[0]],
            };
        }
        b
    }
    fn moved(mut self, v: V) -> Self {
        for i in 0..3 {
            self.min[i] += v[i];
            self.max[i] += v[i]
        }
        self
    }
}
struct Item {
    bounds: Bounds,
    path: String,
    tags: Vec<String>,
}
/// Node names follow Godot's PascalCase, so open_door becomes OpenDoor.
fn pascal(id: &str) -> String {
    id.split('_')
        .map(|word| match word.split_at_checked(1) {
            Some((first, rest)) => first.to_uppercase() + rest,
            None => String::new(),
        })
        .collect()
}
fn vec3(v: V) -> String {
    format!("Vector3({:.6}, {:.6}, {:.6})", v[0], v[1], v[2])
}
#[derive(Default)]
struct Scene {
    refs: BTreeMap<String, usize>,
    resources: String,
    body: String,

    names: Vec<String>,
}
impl Scene {
    fn reference(&mut self, path: &str) -> usize {
        let n = self.refs.len() + 1;
        *self.refs.entry(path.into()).or_insert(n)
    }
    fn instance(&mut self, name: &str, path: &str, pos: V, yaw: i32, scale: f64) {
        let id = self.reference(path);
        self.body+=&format!("\n[node name=\"{name}\" parent=\".\" instance=ExtResource(\"{id}\")]\nposition = {}\nrotation = {}\nscale = {}\n",vec3(pos),vec3([0.,(yaw as f64).to_radians(),0.]),vec3([scale;3]));
    }
    fn block(&mut self, name: &str, c: V, size: V, visible: bool) {
        self.resources += &format!(
            "\n[sub_resource type=\"BoxShape3D\" id=\"{name}\"]\nsize = {}\n",
            vec3(size)
        );
        self.body+=&format!("\n[node name=\"{name}\" type=\"StaticBody3D\" parent=\".\"]\nposition = {}\n\n[node name=\"Shape\" type=\"CollisionShape3D\" parent=\"{name}\"]\nshape = SubResource(\"{name}\")\n",vec3(c));
        if visible {
            let material = if name == "Floor" { "floor" } else { "wall" };
            self.resources+=&format!("\n[sub_resource type=\"BoxMesh\" id=\"{name}_mesh\"]\nmaterial = SubResource(\"{material}\")\nsize = {}\n",vec3(size));
            self.body+=&format!("\n[node name=\"Surface\" type=\"MeshInstance3D\" parent=\"{name}\"]\nmesh = SubResource(\"{name}_mesh\")\n");
        }
    }
    fn finish(self, id: &str) -> String {
        let mut s = "[gd_scene format=3]\n".to_owned();
        for (path, i) in self.refs {
            s +=
                &format!("\n[ext_resource type=\"PackedScene\" path=\"res://{path}\" id=\"{i}\"]\n")
        }
        s + &self.resources
            + &format!("\n[node name=\"{}\" type=\"Node3D\"]\n", pascal(id))
            + &self.body
    }
}
fn shell(scene: &mut Scene, p: &Prefab, clear: f64) -> Result<Vec<Bounds>> {
    let [w, h, d] = p.room.ok_or("walls need room dimensions")?;
    if w <= 0. || h < 2.5 || d <= 0. {
        return Err("invalid room dimensions".into());
    }
    scene.resources+="\n[sub_resource type=\"StandardMaterial3D\" id=\"floor\"]\nalbedo_color = Color(0.32,0.39,0.43,1)\n\n[sub_resource type=\"StandardMaterial3D\" id=\"wall\"]\nalbedo_color = Color(0.78,0.81,0.82,1)\n";
    scene.block("Floor", [0., -0.06, 0.], [w, 0.12, d], true);
    if p.ceiling {
        scene.block("Ceiling", [0., h + 0.06, 0.], [w, 0.12, d], true);
        scene.body += "layers = 2\n";
    }
    let mut keep = vec![];
    for (side, doors) in &p.walls {
        let (a, sign, yaw) = wall(side)?;
        let label = pascal(side);
        let t = 2 - a;
        let axis = [w, h, d];
        let edge = sign * axis[a] / 2.;
        let mut start = -axis[t] / 2.;
        for (i, center) in doors
            .iter()
            .copied()
            .chain(std::iter::once(axis[t] / 2. + 0.60))
            .enumerate()
        {
            let end = center - 0.60;
            if end <= start || end > axis[t] / 2. + 0.001 {
                return Err(format!("bad opening on {side}").into());
            }
            let mut point = [0., h / 2., 0.];
            point[a] = edge;
            point[t] = (end + start) / 2.;
            let mut size = [0.14, h, 0.14];
            size[t] = end - start;
            scene.block(&format!("{label}{i}"), point, size, true);
            if side == "south" {
                scene.body += "layers = 2\n";
            }
            if i < doors.len() {
                point[t] = center;
                point[1] = (h + 2.47) / 2.;
                size[t] = 1.2;
                size[1] = h - 2.47;
                scene.block(&format!("Lintel{label}{i}"), point, size, true);
                if side == "south" {
                    scene.body += "layers = 2\n";
                }
                point[1] = 0.;
                size[1] = 2.47;
                size[a] = 2. * clear;
                keep.push(Bounds::centered(point, size));
                scene.names.push(format!("Door{label}{i}"));
                scene.body+=&format!("\n[node name=\"Socket{label}{i}\" type=\"Marker3D\" parent=\".\"]\nposition = {}\nrotation = {}\n",vec3(point),vec3([0.,(yaw as f64).to_radians(),0.]));
                start = center + 0.60;
            }
        }
    }
    Ok(keep)
}
fn wall(side: &str) -> Result<(usize, f64, i32)> {
    Ok(match side {
        "north" => (2, -1., 0),
        "south" => (2, 1., 180),
        "west" => (0, -1., 90),
        "east" => (0, 1., -90),
        _ => return Err(format!("invalid wall {side}").into()),
    })
}
fn place(p: &Prefab, plan: &Plan, lib: &Library, scene: &mut Scene) -> Result<Bounds> {
    if p.room.is_none() && (!p.walls.is_empty() || p.ceiling) {
        return Err("walls and ceilings require room dimensions".into());
    }
    let mut reserved = if p.room.is_some() {
        shell(scene, p, plan.clearance.max(1.1))?
    } else {
        vec![]
    };
    for &[x, z, w, d] in &p.routes {
        if w <= 0. || d <= 0. {
            return Err("invalid route".into());
        }
        reserved.push(Bounds::centered([x, 1., z], [w, 2., d]));
    }
    doors(p, plan, lib, scene)?;
    let mut placed = BTreeMap::<String, Bounds>::new();
    let mut total = p.room.map(|s| Bounds::centered([0., s[1] / 2., 0.], s));
    for slot in &p.slots {
        let item = lib
            .get(&slot.prefab)
            .ok_or_else(|| format!("unresolved prefab {}", slot.prefab))?;
        let n = slot.repeat.map_or(1, |(n, _)| n);
        if !(1..=10000).contains(&n) || !valid(&slot.name) || slot.yaw % 90 != 0 || slot.gap < 0. {
            return Err("invalid slot".into());
        }
        for k in 0..n {
            let name = if n == 1 {
                slot.name.clone()
            } else {
                format!("{}{}", slot.name, k + 1)
            };
            let (pos, yaw) = position(slot, k, item.bounds, p.room, plan.grid, &placed)
                .map_err(|error| format!("{name} {error}"))?;
            let bounds = item.bounds.turn(yaw).moved(pos);
            free(bounds, p.room, &reserved, &placed)
                .map_err(|error| format!("{}: {name} {error}", p.id))?;
            if placed.insert(name.clone(), bounds).is_some() || scene.names.contains(&name) {
                return Err("duplicate slot".into());
            }
            total = Some(total.map_or(bounds, |v| v.merge(bounds)));
            scene.instance(&name, &item.path, pos, yaw, 1.);
        }
    }
    total.ok_or_else(|| "empty prefab".into())
}
/// Put the plan's door in every opening.
fn doors(p: &Prefab, plan: &Plan, lib: &Library, scene: &mut Scene) -> Result<()> {
    if p.walls.values().all(Vec::is_empty) {
        return Ok(());
    }
    let door = lib
        .get(&plan.doorway)
        .ok_or("set doorway to a compatible functional prefab")?;
    let room = p.room.ok_or("walls need room dimensions")?;
    for (side, list) in &p.walls {
        let (a, sign, yaw) = wall(side)?;
        for (i, c) in list.iter().enumerate() {
            let mut v = [0.; 3];
            v[a] = sign * room[a] / 2.;
            v[2 - a] = *c;
            scene.instance(&format!("Door{}{i}", pascal(side)), &door.path, v, yaw, 1.);
        }
    }
    Ok(())
}
/// Where one copy of a slot stands and how it is turned: on the grid, against a wall, under the
/// ceiling or on another thing.
fn position(
    slot: &Slot,
    copy: usize,
    size: Bounds,
    room: Option<V>,
    grid: f64,
    placed: &BTreeMap<String, Bounds>,
) -> Result<(V, i32)> {
    let step = slot.repeat.map_or([0.; 3], |(_, step)| step);
    let mut pos: V = std::array::from_fn(|i| slot.at[i] + step[i] * copy as f64);
    if grid > 0. && room.is_some() {
        for i in [0, 2] {
            pos[i] = (pos[i] / grid).round() * grid
        }
    }
    let against = slot.wall.as_deref().map(wall).transpose()?;
    let yaw = slot.yaw + against.map_or(0, |(_, _, yaw)| yaw);
    let b = size.turn(yaw);
    if let Some((a, sign, _)) = against {
        let edge = if sign > 0. { b.max[a] } else { b.min[a] };
        pos[a] = sign * (room.ok_or("wall outside room")?[a] / 2. - 0.075 - slot.gap) - edge;
    }
    if slot.ceiling {
        pos[1] = room.ok_or("ceiling outside room")?[1] - b.max[1] - slot.gap
    }
    if let Some(parent) = &slot.on {
        let surface = placed.get(parent).ok_or("unknown support")?;
        pos[1] += surface.max[1] - b.min[1];
        for i in [0, 2] {
            pos[i] += (surface.min[i] + surface.max[i]) / 2.;
            if b.min[i] + pos[i] < surface.min[i] - 0.001
                || b.max[i] + pos[i] > surface.max[i] + 0.001
            {
                return Err(format!("overhangs {parent}").into());
            }
        }
    }
    Ok((pos, yaw))
}
/// Check that a thing is inside the room and clear of doors, routes and what stands there.
fn free(
    bounds: Bounds,
    room: Option<V>,
    reserved: &[Bounds],
    placed: &BTreeMap<String, Bounds>,
) -> Result<()> {
    if let Some([w, h, d]) = room {
        if bounds.min[0] < -w / 2. + 0.07
            || bounds.max[0] > w / 2. - 0.07
            || bounds.min[2] < -d / 2. + 0.07
            || bounds.max[2] > d / 2. - 0.07
            || bounds.max[1] > h + 0.001
            || bounds.min[1] < -0.001
        {
            return Err("is outside the room".into());
        }
    }
    if reserved.iter().any(|area| area.overlaps(bounds)) {
        return Err("obstructs a door or route".into());
    }
    if let Some((other, _)) = placed.iter().find(|(_, area)| area.overlaps(bounds)) {
        return Err(format!("intersects {other}").into());
    }
    Ok(())
}
/// Adds a catalogue asset as an object scene.
fn object(id: &str, plan: &Plan, rows: &[Value], made: &mut Made) -> Result<()> {
    let row = rows
        .iter()
        .find(|r| r["id"] == *id)
        .ok_or_else(|| format!("asset missing: {id}"))?;
    let size: V = serde_json::from_value(row["dimensions"].clone())?;
    let offset: V = serde_json::from_value(row["offset"].clone())?;
    let tags: Vec<String> = serde_json::from_value(row["tags"].clone())?;
    let scale = row["scale"].as_f64().ok_or("invalid scale")?;
    let src = row["path"].as_str().ok_or("invalid asset path")?;
    if !valid(id)
        || !Path::new(src).is_file()
        || row["status"] != "imported"
        || scale <= 0.
        || made.lib.contains_key(id)
    {
        return Err(format!("bad asset {id}").into());
    }
    let mut scene = Scene::default();
    scene.instance("Model", src, offset, 0, scale);
    if plan.solid.iter().any(|solid| solid == id) {
        scene.block("Body", [0., size[1] / 2., 0.], size, false);
    }
    let path = format!("{}/objects/{id}.tscn", plan.output);
    made.files.insert(path.clone(), scene.finish(id));
    made.index.push(json!({"id":format!("object_{id}"),"category":"objects","path":path,"tags":tags,"dimensions":size,"dependencies":[id]}));
    made.keep(id, size, &path, &tags);
    Ok(())
}
/// Adds a scene that was made by hand.
fn existing(id: &str, ext: &Existing, made: &mut Made) -> Result<()> {
    if ext.dependencies.iter().any(|d| !made.lib.contains_key(d)) {
        return Err(format!("unknown dependency for {id}").into());
    }
    if !valid(id)
        || made.lib.contains_key(id)
        || !ext.path.starts_with("prefabs/")
        || !ext.path.ends_with(".tscn")
        || ext.path.contains("..")
        || !Path::new(&ext.path).is_file()
        || ext.size.iter().any(|n| *n <= 0.)
    {
        return Err(format!("invalid existing scene {id}").into());
    }
    made.index.push(json!({"id":id,"category":ext.category,"path":ext.path,"tags":ext.tags,"dimensions":ext.size,"dependencies":ext.dependencies}));
    made.keep(id, ext.size, &ext.path, &ext.tags);
    Ok(())
}
fn prefab(p: &Prefab, plan: &Plan, made: &mut Made) -> Result<()> {
    if !valid(&p.id)
        || made.lib.contains_key(&p.id)
        || !matches!(
            p.category.as_str(),
            "functional" | "assemblies" | "modules" | "environments"
        )
    {
        return Err(format!("invalid prefab {}", p.id).into());
    }
    let mut scene = Scene::default();
    let bounds = place(p, plan, &made.lib, &mut scene)?;
    fittings(p, &mut scene)?;
    let path = format!("{}/{}/{}.tscn", plan.output, p.category, p.id);
    let mut deps: Vec<_> = p.slots.iter().map(|s| s.prefab.clone()).collect();
    if p.walls.values().any(|d| !d.is_empty()) {
        deps.push(plan.doorway.clone())
    }
    deps.sort();
    deps.dedup();
    let mut tags = p.tags.clone();
    for key in &deps {
        tags.extend_from_slice(&made.lib[key].tags)
    }
    tags.sort();
    tags.dedup();
    made.index.push(json!({"id":p.id,"path":path,"category":p.category,"dimensions":bounds.size().map(|x|(x*1000.).round()/1000.),"tags":p.tags,"dependencies":deps,"capabilities":p.markers.keys().collect::<Vec<_>>()}));
    made.files.insert(path.clone(), scene.finish(&p.id));
    made.lib.insert(p.id.clone(), Item { bounds, path, tags });
    Ok(())
}
/// The markers, lights and camera of a prefab.
fn fittings(p: &Prefab, scene: &mut Scene) -> Result<()> {
    for (name, point) in &p.markers {
        if !valid(name) {
            return Err("bad marker".into());
        }
        scene.body += &format!(
            "\n[node name=\"{name}\" type=\"Marker3D\" parent=\".\"]\nposition = {}\n",
            vec3(*point)
        );
    }
    for (i, &[x, y, z, energy]) in p.lights.iter().enumerate() {
        scene.body+=&format!("\n[node name=\"Light{i}\" type=\"OmniLight3D\" parent=\".\"]\nposition = {}\nlight_color = Color(1,0.95,0.88,1)\nlight_energy = {energy}\nomni_range = 5.2\nomni_attenuation = 0.65\n",vec3([x,y,z]));
    }
    if let Some([x, y, z, width]) = p.camera {
        scene.resources+="\n[sub_resource type=\"Environment\" id=\"sky\"]\nbackground_mode = 1\nbackground_color = Color(0.065,0.092,0.14,1)\nambient_light_source = 2\nambient_light_color = Color(0.83,0.9,1,1)\nambient_light_energy = 0.36\nssao_enabled = true\nssao_radius = 0.65\nssao_intensity = 3.0\ntonemap_mode = 2\n";
        scene.body+=&format!("\n[node name=\"Ambient\" type=\"WorldEnvironment\" parent=\".\"]\nenvironment = SubResource(\"sky\")\n\n[node name=\"Sun\" type=\"DirectionalLight3D\" parent=\".\"]\nrotation = Vector3(-1.15,-0.52,0)\nlight_energy = 0.48\nshadow_enabled = true\n\n[node name=\"Overview\" type=\"Camera3D\" parent=\".\"]\ncull_mask = 1048573\nprojection = 1\nposition = {}\nrotation = Vector3({},0,0)\nsize = {width}\ncurrent = true\n",vec3([x,y,z]),-y.atan2(z));
    }
    Ok(())
}
/// What a plan has made so far. Later prefabs use earlier ones.
#[derive(Default)]
struct Made {
    files: BTreeMap<String, String>,
    lib: Library,
    index: Vec<Value>,
}
impl Made {
    /// Offer a thing that stands on the floor to later prefabs.
    fn keep(&mut self, id: &str, size: V, path: &str, tags: &[String]) {
        let item = Item {
            bounds: Bounds::centered([0., size[1] / 2., 0.], size),
            path: path.to_owned(),
            tags: tags.to_vec(),
        };
        self.lib.insert(id.to_owned(), item);
    }
}
pub(super) fn compile(plan: &Plan, rows: &[Value]) -> Result<BTreeMap<String, String>> {
    let out = &plan.output;
    if !out.starts_with("prefabs/") || !valid(&out[8..]) {
        return Err("expected prefabs/group".into());
    }
    let mut made = Made::default();
    for id in &plan.assets {
        object(id, plan, rows, &mut made)?;
    }
    for (id, ext) in &plan.existing {
        existing(id, ext, &mut made)?;
    }
    for p in &plan.prefabs {
        prefab(p, plan, &mut made)?;
    }
    let index = serde_json::to_string_pretty(&made.index)? + "\n";
    made.files.insert(format!("{out}/index.json"), index);
    Ok(made.files)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build(slots: Value) -> Result<BTreeMap<String, String>> {
        let plan: Plan = serde_json::from_value(json!({
            "output":"prefabs/test", "assets":["desk","mouse"],
            "prefabs":[{"id":"bench","category":"assemblies","slots":slots}]
        }))?;
        let catalog = read("../../source_assets/catalogue.json")?;
        let mut rows = catalog.as_array().unwrap().clone();
        for row in &mut rows {
            row["path"] = json!(format!("../../{}", row["path"].as_str().unwrap()));
        }
        compile(&plan, &rows)
    }

    #[test]
    fn deterministic_surface() {
        let slots =
            json!([{"name":"Base","prefab":"desk"},{"name":"Input","prefab":"mouse","on":"Base"}]);
        let a = build(slots.clone()).unwrap();
        assert_eq!(a, build(slots).unwrap());
        let output = &a["prefabs/test/assemblies/bench.tscn"];
        assert!(output.contains("position = Vector3(0.000000, 0.753439, 0.000000)"));
        assert!(output.contains("[node name=\"Bench\" type=\"Node3D\"]"));
        assert_eq!(pascal("server_room"), "ServerRoom");
    }

    #[test]
    fn reject_invalid_layouts() {
        for (slots, expected) in [
            (json!([{"name":"A","prefab":"unknown"}]), "unresolved"),
            (
                json!([{"name":"A","prefab":"desk","repeat":[2,[0.4,0,0]]}]),
                "intersects",
            ),
            (
                json!([{"name":"A","prefab":"desk"},{"name":"B","prefab":"mouse","on":"A","at":[1,0,0]}]),
                "overhangs",
            ),
        ] {
            assert!(build(slots).unwrap_err().to_string().contains(expected));
        }
    }

    #[test]
    fn rotated_footprint() {
        let b = Bounds::centered([2., 1., 0.], [2., 2., 1.]).turn(90);
        assert_eq!(b.min, [-0.5, 0., -3.]);
        assert_eq!(b.max, [0.5, 2., -1.]);
        assert!(!b.overlaps(b.moved([1., 0., 0.])));
    }
}
