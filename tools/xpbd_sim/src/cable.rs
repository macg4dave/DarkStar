#![allow(clippy::result_large_err)]

use godot::prelude::*;

/// Real-time XPBD elastic rod/cable solver for desk leads, power flex and cords.
/// Combines inextensible segment constraints, 2-hop bending stiffness, pinned endpoints
/// and per-node surface/obstacle collision resolution.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct XpbdCable {
    pos: Vec<Vector3>,
    prev: Vec<Vector3>,
    vel: Vec<Vector3>,
    seg_len: f32,
    radius: f32,
    bend_compliance: f32,
    substeps: usize,
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for XpbdCable {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            pos: Vec::new(),
            prev: Vec::new(),
            vel: Vec::new(),
            seg_len: 0.05,
            radius: 0.003,
            bend_compliance: 0.008,
            substeps: 4,
            base,
        }
    }
}

impl XpbdCable {
    fn solve_segments(&mut self, dt2: f32) {
        let n = self.pos.len();
        let alpha = 1.0e-7_f32 / dt2;
        for i in 0..n.saturating_sub(1) {
            let w1 = if i == 0 { 0.0 } else { 1.0 };
            let w2 = if i + 1 == n - 1 { 0.0 } else { 1.0 };
            let w_sum = w1 + w2;
            if w_sum <= 0.0 {
                continue;
            }
            let diff = self.pos[i] - self.pos[i + 1];
            let len = diff.length();
            if len < 1.0e-6 {
                continue;
            }
            let corr = (len - self.seg_len) / (w_sum + alpha);
            let dir = diff / len;
            if w1 > 0.0 {
                self.pos[i] -= dir * (corr * w1);
            }
            if w2 > 0.0 {
                self.pos[i + 1] += dir * (corr * w2);
            }
        }
    }

    fn solve_bending(&mut self, dt2: f32) {
        let n = self.pos.len();
        if n < 3 {
            return;
        }
        let target = self.seg_len * 2.0;
        let alpha = self.bend_compliance / dt2;
        for i in 0..(n - 2) {
            let j = i + 2;
            let w1 = if i == 0 { 0.0 } else { 1.0 };
            let w2 = if j == n - 1 { 0.0 } else { 1.0 };
            let w_sum = w1 + w2;
            if w_sum <= 0.0 {
                continue;
            }
            let diff = self.pos[i] - self.pos[j];
            let len = diff.length();
            if len < 1.0e-6 || len >= target {
                continue;
            }
            let corr = (len - target) / (w_sum + alpha);
            let dir = diff / len;
            if w1 > 0.0 {
                self.pos[i] -= dir * (corr * w1);
            }
            if w2 > 0.0 {
                self.pos[j] += dir * (corr * w2);
            }
        }
    }

    fn solve_support(&mut self, sup: &[f32]) {
        if sup.len() != self.pos.len() {
            return;
        }
        let n = self.pos.len();
        for i in 1..n.saturating_sub(1) {
            let floor_y = sup[i] + self.radius;
            if self.pos[i].y < floor_y {
                self.pos[i].y = floor_y;
            }
        }
    }
}

#[godot_api]
impl XpbdCable {
    /// Initialize a cable between `start` and `end` with total `length` and `segments` pieces.
    #[func]
    fn setup(&mut self, start: Vector3, end: Vector3, length: f32, segments: i32, radius: f32) {
        let segs = segments.clamp(4, 48) as usize;
        let dist = start.distance_to(end);
        let total = length.max(dist);
        self.seg_len = total / (segs as f32);
        self.radius = radius.max(0.001);
        let sag = (total * total - dist * dist).max(0.0).sqrt() * 0.35;

        self.pos.clear();
        self.prev.clear();
        self.vel.clear();
        for i in 0..=segs {
            let t = (i as f32) / (segs as f32);
            let mut p = start.lerp(end, t);
            p.y -= sag * 4.0 * t * (1.0 - t);
            self.pos.push(p);
            self.prev.push(p);
            self.vel.push(Vector3::ZERO);
        }
    }

    #[func]
    fn set_endpoints(&mut self, start: Vector3, end: Vector3) {
        if let Some(first) = self.pos.first_mut() {
            *first = start;
        }
        if let Some(last) = self.pos.last_mut() {
            *last = end;
        }
    }

    /// Advance the cable by `delta` seconds with per-node floor/obstacle support heights.
    #[func]
    fn step(&mut self, delta: f32, gravity: Vector3, support_y: PackedFloat32Array) {
        let n = self.pos.len();
        if n < 3 || delta <= 0.0 {
            return;
        }
        let dt = delta.min(1.0 / 30.0) / (self.substeps as f32);
        let dt2 = dt * dt;
        let sup = support_y.as_slice();
        let start = self.pos[0];
        let end = self.pos[n - 1];

        for _ in 0..self.substeps {
            for i in 1..(n - 1) {
                self.prev[i] = self.pos[i];
                let v = self.vel[i] * 0.96 + gravity * dt;
                self.vel[i] = v;
                self.pos[i] += v * dt;
            }
            self.pos[0] = start;
            self.pos[n - 1] = end;
            self.solve_segments(dt2);
            self.solve_bending(dt2);
            self.solve_support(sup);
            self.pos[0] = start;
            self.pos[n - 1] = end;
            for i in 1..(n - 1) {
                self.vel[i] = (self.pos[i] - self.prev[i]) / dt;
            }
        }
    }

    #[func]
    fn points(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.pos.as_slice())
    }
}
