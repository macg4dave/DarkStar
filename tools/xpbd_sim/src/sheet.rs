use godot::prelude::*;

#[derive(Clone, Copy)]
struct DistanceConstraint {
    a: usize,
    b: usize,
    rest: f32,
    compliance: f32,
}

#[derive(Clone, Copy)]
struct BendConstraint {
    a: usize,
    b: usize,
    rest: f32,
    compliance: f32,
}

/// Real-time XPBD thin-shell solver for flexible office paper sheets.
/// Combines inextensible structural/shear distance constraints, second-ring bending
/// stiffness with optional crease plasticity, anisotropic aerodynamic drag, pin
/// constraints (for hand grip or paperweights), and per-vertex support surface contact.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct XpbdSheet {
    cols: usize,
    rows: usize,
    width: f32,
    length: f32,
    pos: Vec<Vector3>,
    prev: Vec<Vector3>,
    vel: Vec<Vector3>,
    inv_mass: Vec<f32>,
    base_inv_mass: Vec<f32>,
    pinned: Vec<bool>,
    pin_targets: Vec<Vector3>,
    stretch: Vec<DistanceConstraint>,
    bend: Vec<BendConstraint>,
    bend_compliance: f32,
    crease_threshold: f32,
    substeps: usize,
    drag_normal: f32,
    drag_edge: f32,
    sleeping: bool,
    sleep_timer: f32,
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for XpbdSheet {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            cols: 0,
            rows: 0,
            width: 0.21,
            length: 0.297,
            pos: Vec::new(),
            prev: Vec::new(),
            vel: Vec::new(),
            inv_mass: Vec::new(),
            base_inv_mass: Vec::new(),
            pinned: Vec::new(),
            pin_targets: Vec::new(),
            stretch: Vec::new(),
            bend: Vec::new(),
            bend_compliance: 0.0025,
            crease_threshold: 0.35,
            substeps: 4,
            drag_normal: 4.5,
            drag_edge: 0.6,
            sleeping: false,
            sleep_timer: 0.0,
            base,
        }
    }
}

#[godot_api]
impl XpbdSheet {
    /// Initialize a rectangular thin-shell paper grid in world space.
    /// Local +X runs along length (top to bottom), +Z along width (left to right), +Y is sheet normal.
    #[func]
    fn setup(
        &mut self,
        length: f32,
        width: f32,
        cols: i32,
        rows: i32,
        mass: f32,
        origin: Transform3D,
    ) {
        let c = cols.clamp(2, 24) as usize;
        let r = rows.clamp(2, 32) as usize;
        self.cols = c;
        self.rows = r;
        self.length = length.max(0.02);
        self.width = width.max(0.02);
        let count = (c + 1) * (r + 1);
        let pt_mass = (mass.max(0.001)) / (count as f32);
        let inv_m = 1.0 / pt_mass;

        self.pos.clear();
        self.prev.clear();
        self.vel.clear();
        self.inv_mass.clear();
        self.base_inv_mass.clear();
        self.pinned.clear();
        self.pin_targets.clear();
        self.stretch.clear();
        self.bend.clear();

        for row in 0..=r {
            let v = (row as f32) / (r as f32);
            let x = (0.5 - v) * self.length;
            for col in 0..=c {
                let u = (col as f32) / (c as f32);
                let z = (u - 0.5) * self.width;
                let world_p = origin * Vector3::new(x, 0.0, z);
                self.pos.push(world_p);
                self.prev.push(world_p);
                self.vel.push(Vector3::ZERO);
                self.inv_mass.push(inv_m);
                self.base_inv_mass.push(inv_m);
                self.pinned.push(false);
                self.pin_targets.push(world_p);
            }
        }

        let stride = c + 1;
        let idx = |row: usize, col: usize| row * stride + col;

        // Structural + shear stretch constraints (near-inextensible for real paper).
        let stretch_comp = 1.0e-7_f32;
        for row in 0..=r {
            for col in 0..=c {
                let i = idx(row, col);
                if col < c {
                    let j = idx(row, col + 1);
                    self.stretch.push(DistanceConstraint {
                        a: i,
                        b: j,
                        rest: self.pos[i].distance_to(self.pos[j]),
                        compliance: stretch_comp,
                    });
                }
                if row < r {
                    let j = idx(row + 1, col);
                    self.stretch.push(DistanceConstraint {
                        a: i,
                        b: j,
                        rest: self.pos[i].distance_to(self.pos[j]),
                        compliance: stretch_comp,
                    });
                }
                if row < r && col < c {
                    let j = idx(row + 1, col + 1);
                    self.stretch.push(DistanceConstraint {
                        a: i,
                        b: j,
                        rest: self.pos[i].distance_to(self.pos[j]),
                        compliance: stretch_comp * 2.0,
                    });
                    let a2 = idx(row, col + 1);
                    let b2 = idx(row + 1, col);
                    self.stretch.push(DistanceConstraint {
                        a: a2,
                        b: b2,
                        rest: self.pos[a2].distance_to(self.pos[b2]),
                        compliance: stretch_comp * 2.0,
                    });
                }
            }
        }

        // Isometric 2-hop bending constraints along rows, columns and diagonals.
        for row in 0..=r {
            for col in 0..=c {
                let i = idx(row, col);
                if col + 2 <= c {
                    let j = idx(row, col + 2);
                    self.bend.push(BendConstraint {
                        a: i,
                        b: j,
                        rest: self.pos[i].distance_to(self.pos[j]),
                        compliance: self.bend_compliance,
                    });
                }
                if row + 2 <= r {
                    let j = idx(row + 2, col);
                    self.bend.push(BendConstraint {
                        a: i,
                        b: j,
                        rest: self.pos[i].distance_to(self.pos[j]),
                        compliance: self.bend_compliance,
                    });
                }
            }
        }
        self.sleeping = false;
        self.sleep_timer = 0.0;
    }

    /// Tune paper bending compliance (lower = stiffer cardstock, higher = softer tissue).
    #[func]
    fn set_bend_compliance(&mut self, compliance: f32) {
        self.bend_compliance = compliance.clamp(1.0e-5, 1.0);
        for b in &mut self.bend {
            b.compliance = self.bend_compliance;
        }
    }

    /// Snap all particles to a rigid transform (e.g. on teleport, restore or spawn).
    #[func]
    fn reset_pose(&mut self, origin: Transform3D) {
        let stride = self.cols + 1;
        for row in 0..=self.rows {
            let v = (row as f32) / (self.rows as f32);
            let x = (0.5 - v) * self.length;
            for col in 0..=self.cols {
                let u = (col as f32) / (self.cols as f32);
                let z = (u - 0.5) * self.width;
                let i = row * stride + col;
                let world_p = origin * Vector3::new(x, 0.0, z);
                self.pos[i] = world_p;
                self.prev[i] = world_p;
                self.vel[i] = Vector3::ZERO;
            }
        }
        self.sleeping = false;
        self.sleep_timer = 0.0;
    }

    #[func]
    fn clear_pins(&mut self) {
        for i in 0..self.pinned.len() {
            self.pinned[i] = false;
            self.inv_mass[i] = self.base_inv_mass[i];
        }
    }

    /// Pin particles within `radius` of a world-space point (e.g. hand grip or paperweight).
    #[func]
    fn pin_near(&mut self, world_point: Vector3, radius: f32) {
        let r_sq = radius * radius;
        let mut any = false;
        let mut nearest = 0usize;
        let mut best_sq = f32::MAX;
        for (i, p) in self.pos.iter().enumerate() {
            let d_sq = p.distance_squared_to(world_point);
            if d_sq < best_sq {
                best_sq = d_sq;
                nearest = i;
            }
            if d_sq <= r_sq {
                self.pinned[i] = true;
                self.pin_targets[i] = *p;
                self.inv_mass[i] = 0.0;
                any = true;
            }
        }
        if !any && !self.pos.is_empty() {
            self.pinned[nearest] = true;
            self.pin_targets[nearest] = self.pos[nearest];
            self.inv_mass[nearest] = 0.0;
        }
        self.sleeping = false;
        self.sleep_timer = 0.0;
    }

    /// Move all currently pinned particles by a world-space rigid delta transform.
    #[func]
    fn move_pins(&mut self, delta_transform: Transform3D) {
        let mut moved = false;
        for i in 0..self.pinned.len() {
            if self.pinned[i] {
                self.pin_targets[i] = delta_transform * self.pin_targets[i];
                moved = true;
            }
        }
        if moved {
            self.sleeping = false;
            self.sleep_timer = 0.0;
        }
    }

    #[func]
    fn wake(&mut self) {
        self.sleeping = false;
        self.sleep_timer = 0.0;
    }

    #[func]
    fn is_sleeping(&self) -> bool {
        self.sleeping
    }

    /// Advance the XPBD thin-shell simulation by `delta` seconds.
    /// `support_y` has one entry per particle: the highest solid surface Y directly under that
    /// particle (or `-1000.0` when overhanging empty air).
    #[func]
    fn step(&mut self, delta: f32, gravity: Vector3, support_y: PackedFloat32Array) {
        if self.pos.is_empty() || self.sleeping || delta <= 0.0 {
            return;
        }
        let dt = delta.min(1.0 / 30.0) / (self.substeps as f32);
        let dt2 = dt * dt;
        let sup = support_y.as_slice();
        let has_sup = sup.len() == self.pos.len();
        let friction_damp = 0.72_f32;

        for _ in 0..self.substeps {
            // 1. Predict positions with gravity + anisotropic aerodynamic drag.
            for i in 0..self.pos.len() {
                self.prev[i] = self.pos[i];
                if self.pinned[i] {
                    self.pos[i] = self.pin_targets[i];
                    self.vel[i] = Vector3::ZERO;
                    continue;
                }
                let v = self.vel[i];
                let drag = -v * (self.drag_edge + self.drag_normal * v.y.abs().min(2.0));
                let next_v = v + (gravity + drag) * dt;
                self.vel[i] = next_v;
                self.pos[i] += next_v * dt;
            }

            // 2. Solve inextensible stretch constraints.
            for c in &self.stretch {
                let w1 = self.inv_mass[c.a];
                let w2 = self.inv_mass[c.b];
                let w_sum = w1 + w2;
                if w_sum <= 0.0 {
                    continue;
                }
                let diff = self.pos[c.a] - self.pos[c.b];
                let len = diff.length();
                if len < 1.0e-6 {
                    continue;
                }
                let alpha = c.compliance / dt2;
                let corr = (len - c.rest) / (w_sum + alpha);
                let dir = diff / len;
                if w1 > 0.0 {
                    self.pos[c.a] -= dir * (corr * w1);
                }
                if w2 > 0.0 {
                    self.pos[c.b] += dir * (corr * w2);
                }
            }

            // 3. Solve bending constraints (with optional crease plasticity).
            for b in &mut self.bend {
                let w1 = self.inv_mass[b.a];
                let w2 = self.inv_mass[b.b];
                let w_sum = w1 + w2;
                if w_sum <= 0.0 {
                    continue;
                }
                let diff = self.pos[b.a] - self.pos[b.b];
                let len = diff.length();
                if len < 1.0e-6 {
                    continue;
                }
                let strain = (b.rest - len) / b.rest.max(1.0e-4);
                if strain > self.crease_threshold {
                    // Plastic creasing: relax rest length slightly when folded sharply.
                    b.rest = b.rest.lerp(len, 0.08);
                }
                let alpha = b.compliance / dt2;
                let corr = (len - b.rest) / (w_sum + alpha);
                let dir = diff / len;
                if w1 > 0.0 {
                    self.pos[b.a] -= dir * (corr * w1);
                }
                if w2 > 0.0 {
                    self.pos[b.b] += dir * (corr * w2);
                }
            }

            // 4. Support surface contact + Coulomb-like tangential friction.
            if has_sup {
                for i in 0..self.pos.len() {
                    if self.pinned[i] {
                        continue;
                    }
                    let floor_y = sup[i] + 0.0004;
                    if self.pos[i].y < floor_y && self.prev[i].y >= floor_y - 0.025 {
                        self.pos[i].y = floor_y;
                        let dx = self.pos[i].x - self.prev[i].x;
                        let dz = self.pos[i].z - self.prev[i].z;
                        self.pos[i].x = self.prev[i].x + dx * (1.0 - friction_damp);
                        self.pos[i].z = self.prev[i].z + dz * (1.0 - friction_damp);
                    }
                }
            }

            // 5. Update velocities from XPBD position deltas.
            for i in 0..self.pos.len() {
                if self.pinned[i] {
                    self.vel[i] = Vector3::ZERO;
                } else {
                    self.vel[i] = (self.pos[i] - self.prev[i]) / dt;
                }
            }
        }

        // Sleep once all vertices settle.
        let mut max_speed_sq = 0.0_f32;
        for v in &self.vel {
            max_speed_sq = max_speed_sq.max(v.length_squared());
        }
        if max_speed_sq < 0.0004 {
            self.sleep_timer += delta;
            if self.sleep_timer > 0.35 {
                self.sleeping = true;
            }
        } else {
            self.sleep_timer = 0.0;
        }
    }

    /// Return current particle positions in world space.
    #[func]
    fn world_positions(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.pos.as_slice())
    }

    /// Return current particle positions transformed into `inv_origin` local space.
    #[func]
    fn local_positions(&self, inv_origin: Transform3D) -> PackedVector3Array {
        let mut out = Vec::with_capacity(self.pos.len());
        for p in &self.pos {
            out.push(inv_origin * *p);
        }
        PackedVector3Array::from(out.as_slice())
    }

    /// Maximum vertical droop (in metres) below the highest vertex — useful for testing & curl checks.
    #[func]
    fn vertical_span(&self) -> f32 {
        if self.pos.is_empty() {
            return 0.0;
        }
        let mut lo = f32::MAX;
        let mut hi = f32::MIN;
        for p in &self.pos {
            lo = lo.min(p.y);
            hi = hi.max(p.y);
        }
        hi - lo
    }

    #[func]
    fn grid_cols(&self) -> i32 {
        self.cols as i32
    }

    #[func]
    fn grid_rows(&self) -> i32 {
        self.rows as i32
    }
}
