#![allow(clippy::result_large_err)]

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

/// Pure-Rust XPBD thin-shell solver state (testable via `cargo test` without Godot runtime).
pub struct SheetCore {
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
}

impl SheetCore {
    pub fn new() -> Self {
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
            bend_compliance: 0.0008,
            crease_threshold: 0.35,
            substeps: 4,
            drag_normal: 4.5,
            drag_edge: 0.6,
            sleeping: false,
            sleep_timer: 0.0,
        }
    }

    pub fn setup(
        &mut self,
        length: f32,
        width: f32,
        cols: i32,
        rows: i32,
        mass: f32,
        origin: Transform3D,
    ) {
        self.cols = cols.clamp(2, 24) as usize;
        self.rows = rows.clamp(2, 32) as usize;
        self.length = length.max(0.02);
        self.width = width.max(0.02);
        self.build_particles(mass, origin);
        self.build_constraints();
        self.sleeping = false;
        self.sleep_timer = 0.0;
    }

    fn build_particles(&mut self, mass: f32, origin: Transform3D) {
        let count = (self.cols + 1) * (self.rows + 1);
        let inv_m = (count as f32) / mass.max(0.001);
        self.pos.clear();
        self.prev.clear();
        self.vel.clear();
        self.inv_mass.clear();
        self.base_inv_mass.clear();
        self.pinned.clear();
        self.pin_targets.clear();

        for row in 0..=self.rows {
            let x = (0.5 - (row as f32) / (self.rows as f32)) * self.length;
            for col in 0..=self.cols {
                let z = ((col as f32) / (self.cols as f32) - 0.5) * self.width;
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
    }

    fn build_constraints(&mut self) {
        self.stretch.clear();
        self.bend.clear();
        let stride = self.cols + 1;
        let idx = |row: usize, col: usize| row * stride + col;
        let stretch_comp = 1.0e-7_f32;

        for row in 0..=self.rows {
            for col in 0..=self.cols {
                let i = idx(row, col);
                if col < self.cols {
                    self.push_stretch(i, idx(row, col + 1), stretch_comp);
                }
                if row < self.rows {
                    self.push_stretch(i, idx(row + 1, col), stretch_comp);
                }
                if row < self.rows && col < self.cols {
                    self.push_stretch(i, idx(row + 1, col + 1), stretch_comp * 2.0);
                    self.push_stretch(idx(row, col + 1), idx(row + 1, col), stretch_comp * 2.0);
                }
                if col + 2 <= self.cols {
                    self.push_bend(i, idx(row, col + 2));
                }
                if row + 2 <= self.rows {
                    self.push_bend(i, idx(row + 2, col));
                }
            }
        }
    }

    fn push_stretch(&mut self, a: usize, b: usize, compliance: f32) {
        self.stretch.push(DistanceConstraint {
            a,
            b,
            rest: self.pos[a].distance_to(self.pos[b]),
            compliance,
        });
    }

    fn push_bend(&mut self, a: usize, b: usize) {
        self.bend.push(BendConstraint {
            a,
            b,
            rest: self.pos[a].distance_to(self.pos[b]),
            compliance: self.bend_compliance,
        });
    }

    fn predict_particles(&mut self, dt: f32, gravity: Vector3) {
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
    }

    fn solve_stretch(&mut self, dt2: f32) {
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
            let corr = (len - c.rest) / (w_sum + c.compliance / dt2);
            let dir = diff / len;
            if w1 > 0.0 {
                self.pos[c.a] -= dir * (corr * w1);
            }
            if w2 > 0.0 {
                self.pos[c.b] += dir * (corr * w2);
            }
        }
    }

    fn solve_bend(&mut self, dt2: f32) {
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
                b.rest = b.rest.lerp(len, 0.08);
            }
            let corr = (len - b.rest) / (w_sum + b.compliance / dt2);
            let dir = diff / len;
            if w1 > 0.0 {
                self.pos[b.a] -= dir * (corr * w1);
            }
            if w2 > 0.0 {
                self.pos[b.b] += dir * (corr * w2);
            }
        }
    }

    fn solve_support(&mut self, sup: &[f32]) {
        if sup.len() != self.pos.len() {
            return;
        }
        let friction_damp = 0.72_f32;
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

    fn update_sleep(&mut self, delta: f32) {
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

    pub fn set_bend_compliance(&mut self, compliance: f32) {
        self.bend_compliance = compliance.clamp(1.0e-5, 1.0);
        for b in &mut self.bend {
            b.compliance = self.bend_compliance;
        }
    }

    pub fn reset_pose(&mut self, origin: Transform3D) {
        let stride = self.cols + 1;
        for row in 0..=self.rows {
            let x = (0.5 - (row as f32) / (self.rows as f32)) * self.length;
            for col in 0..=self.cols {
                let z = ((col as f32) / (self.cols as f32) - 0.5) * self.width;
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

    pub fn clear_pins(&mut self) {
        for i in 0..self.pinned.len() {
            self.pinned[i] = false;
            self.inv_mass[i] = self.base_inv_mass[i];
        }
    }

    pub fn pin_near(&mut self, world_point: Vector3, radius: f32) {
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

    pub fn move_pins(&mut self, delta_transform: Transform3D) {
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

    pub fn step_slice(&mut self, delta: f32, gravity: Vector3, sup: &[f32]) {
        if self.pos.is_empty() || self.sleeping || delta <= 0.0 {
            return;
        }
        let dt = delta.min(1.0 / 30.0) / (self.substeps as f32);
        let dt2 = dt * dt;

        for _ in 0..self.substeps {
            self.predict_particles(dt, gravity);
            self.solve_stretch(dt2);
            self.solve_bend(dt2);
            self.solve_support(sup);
            for i in 0..self.pos.len() {
                self.vel[i] = if self.pinned[i] {
                    Vector3::ZERO
                } else {
                    (self.pos[i] - self.prev[i]) / dt
                };
            }
        }
        self.update_sleep(delta);
    }

    pub fn vertical_span(&self) -> f32 {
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
}

/// Real-time XPBD thin-shell solver exposed to Godot 4.8 for flexible office paper sheets.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct XpbdSheet {
    core: SheetCore,
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for XpbdSheet {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            core: SheetCore::new(),
            base,
        }
    }
}

#[godot_api]
impl XpbdSheet {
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
        self.core.setup(length, width, cols, rows, mass, origin);
    }

    #[func]
    fn set_bend_compliance(&mut self, compliance: f32) {
        self.core.set_bend_compliance(compliance);
    }

    #[func]
    fn reset_pose(&mut self, origin: Transform3D) {
        self.core.reset_pose(origin);
    }

    #[func]
    fn clear_pins(&mut self) {
        self.core.clear_pins();
    }

    #[func]
    fn pin_near(&mut self, world_point: Vector3, radius: f32) {
        self.core.pin_near(world_point, radius);
    }

    #[func]
    fn move_pins(&mut self, delta_transform: Transform3D) {
        self.core.move_pins(delta_transform);
    }

    #[func]
    fn wake(&mut self) {
        self.core.sleeping = false;
        self.core.sleep_timer = 0.0;
    }

    #[func]
    fn is_sleeping(&self) -> bool {
        self.core.sleeping
    }

    #[func]
    fn step(&mut self, delta: f32, gravity: Vector3, support_y: PackedFloat32Array) {
        self.core.step_slice(delta, gravity, support_y.as_slice());
    }

    #[func]
    fn world_positions(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.core.pos.as_slice())
    }

    #[func]
    fn local_positions(&self, inv_origin: Transform3D) -> PackedVector3Array {
        let mut out = Vec::with_capacity(self.core.pos.len());
        for p in &self.core.pos {
            out.push(inv_origin * *p);
        }
        PackedVector3Array::from(out.as_slice())
    }

    #[func]
    fn vertical_span(&self) -> f32 {
        self.core.vertical_span()
    }

    #[func]
    fn grid_cols(&self) -> i32 {
        self.core.cols as i32
    }

    #[func]
    fn grid_rows(&self) -> i32 {
        self.core.rows as i32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flat_sheet_rests_and_sleeps_on_table() {
        let mut s = SheetCore::new();
        s.setup(0.297, 0.21, 6, 8, 0.005, Transform3D::IDENTITY);
        let sup = vec![0.0_f32; s.pos.len()];
        for _ in 0..120 {
            s.step_slice(1.0 / 120.0, Vector3::new(0.0, -9.81, 0.0), &sup);
        }
        assert!(s.vertical_span() < 0.002, "flat sheet should not droop");
        assert!(s.sleeping, "flat sheet should converge to sleep");
    }

    #[test]
    fn overhanging_sheet_drapes_without_stretching() {
        let mut s = SheetCore::new();
        s.setup(0.297, 0.21, 6, 8, 0.005, Transform3D::IDENTITY);
        let sup: Vec<f32> = s
            .pos
            .iter()
            .map(|p| if p.x < 0.0 { 0.0 } else { -1000.0 })
            .collect();
        for _ in 0..90 {
            s.step_slice(1.0 / 120.0, Vector3::new(0.0, -9.81, 0.0), &sup);
        }
        assert!(
            s.vertical_span() > 0.025,
            "overhanging half should drape downward: {}",
            s.vertical_span()
        );
        for c in &s.stretch {
            let d = s.pos[c.a].distance_to(s.pos[c.b]);
            let rel_err = (d - c.rest).abs() / c.rest;
            assert!(rel_err < 0.06, "paper stretched too much: {:.3}", rel_err);
        }
    }

    #[test]
    fn corner_pin_droops_free_end() {
        let mut s = SheetCore::new();
        s.setup(0.297, 0.21, 6, 8, 0.005, Transform3D::IDENTITY);
        s.pin_near(Vector3::new(0.148, 0.0, -0.105), 0.045);
        for _ in 0..80 {
            s.step_slice(1.0 / 120.0, Vector3::new(0.0, -9.81, 0.0), &[]);
        }
        assert!(
            s.vertical_span() > 0.05,
            "corner-pinned sheet should droop in air: {}",
            s.vertical_span()
        );
    }
}
