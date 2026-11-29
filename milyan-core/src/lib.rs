//! MilYan core — DSP chạy trên luồng âm thanh real-time, viết bằng Rust.
//!
//! Port nguyên xi thuật toán Freeverb (Schroeder/Moorer) từ ReverbDSP của bản Swift:
//! 8 bộ lọc lược (comb) song song + 4 bộ lọc allpass mỗi kênh, chỉnh được
//! wet / room / damping từ phía Swift mỗi lần xử lý buffer.

use std::os::raw::{c_float, c_int};

const COMB_TUNINGS: [usize; 8] = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
const ALLPASS_TUNINGS: [usize; 4] = [556, 441, 341, 225];
const STEREO_SPREAD: usize = 23;

struct Comb {
    buf: Vec<f32>,
    index: usize,
    store: f32,
}

struct Allpass {
    buf: Vec<f32>,
    index: usize,
}

pub struct ReverbDsp {
    combs_l: Vec<Comb>,
    combs_r: Vec<Comb>,
    allpass_l: Vec<Allpass>,
    allpass_r: Vec<Allpass>,
    ready: bool,
}

impl ReverbDsp {
    fn new() -> Self {
        ReverbDsp {
            combs_l: Vec::new(),
            combs_r: Vec::new(),
            allpass_l: Vec::new(),
            allpass_r: Vec::new(),
            ready: false,
        }
    }

    /// Dựng lại các bộ lọc theo sample rate / số kênh. Trả về false nếu không hỗ trợ.
    fn prepare(&mut self, sample_rate: f64, channels: usize, _interleaved: bool) -> bool {
        self.ready = false;
        if !(sample_rate > 8000.0) || channels == 0 || channels > 2 {
            return false;
        }
        let scale = sample_rate / 44100.0;
        self.combs_l = make_combs(&COMB_TUNINGS, 0, scale);
        self.combs_r = make_combs(&COMB_TUNINGS, STEREO_SPREAD, scale);
        self.allpass_l = make_allpass(&ALLPASS_TUNINGS, 0, scale);
        self.allpass_r = make_allpass(&ALLPASS_TUNINGS, STEREO_SPREAD, scale);
        self.ready = true;
        true
    }

    #[inline(always)]
    fn run_channel(&mut self, input: f32, left: bool, feedback: f32, damp: f32) -> f32 {
        let (combs, allpass) = if left {
            (&mut self.combs_l, &mut self.allpass_l)
        } else {
            (&mut self.combs_r, &mut self.allpass_r)
        };
        let mut out = 0.0f32;
        for c in combs.iter_mut() {
            let v = c.buf[c.index];
            c.store = v * (1.0 - damp) + c.store * damp;
            c.buf[c.index] = input + c.store * feedback;
            c.index += 1;
            if c.index >= c.buf.len() {
                c.index = 0;
            }
            out += v;
        }
        for a in allpass.iter_mut() {
            let bufout = a.buf[a.index];
            a.buf[a.index] = out + bufout * 0.5;
            out = bufout - out;
            a.index += 1;
            if a.index >= a.buf.len() {
                a.index = 0;
            }
        }
        out
    }

    /// Audio không đan kênh: left/right là hai con trỏ rời (right = null cho mono).
    /// wet/room/damping là tham số người dùng (wet 0...1, room/damping theo preset).
    fn process_planar(
        &mut self,
        left: *mut f32,
        right: *mut f32,
        frames: usize,
        wet: f32,
        room: f32,
        damping: f32,
    ) {
        if !self.ready || frames == 0 || wet < 0.005 {
            return;
        }
        let feedback = room * 0.28 + 0.7;
        let damp = damping * 0.4;
        let dry_gain = 1.0 - 0.45 * wet;
        let wet_gain = wet * 2.6;
        let lslice = unsafe { std::slice::from_raw_parts_mut(left, frames) };
        if right.is_null() {
            // Mono: chỉ có kênh trái, right coi như bản sao left (giống bản Swift).
            for i in 0..frames {
                let l = lslice[i];
                let input = l * 0.03;
                let wl = self.run_channel(input, true, feedback, damp);
                lslice[i] = clamp(l * dry_gain + wl * wet_gain);
            }
            return;
        }
        let rslice = unsafe { std::slice::from_raw_parts_mut(right, frames) };
        for i in 0..frames {
            let l = lslice[i];
            let r = rslice[i];
            let input = (l + r) * 0.015;
            let wl = self.run_channel(input, true, feedback, damp);
            lslice[i] = clamp(l * dry_gain + wl * wet_gain);
            let wr = self.run_channel(input, false, feedback, damp);
            rslice[i] = clamp(r * dry_gain + wr * wet_gain);
        }
    }

    /// Audio đan kênh: data là buffer liên tục, `channels` = 1 hoặc 2.
    fn process_interleaved(
        &mut self,
        data: *mut f32,
        frames: usize,
        channels: usize,
        wet: f32,
        room: f32,
        damping: f32,
    ) {
        if !self.ready || frames == 0 || channels == 0 || channels > 2 || wet < 0.005 {
            return;
        }
        let feedback = room * 0.28 + 0.7;
        let damp = damping * 0.4;
        let dry_gain = 1.0 - 0.45 * wet;
        let wet_gain = wet * 2.6;
        let step = channels.max(1);
        let slice = unsafe { std::slice::from_raw_parts_mut(data, frames * step) };
        for i in 0..frames {
            let base = i * step;
            let l = slice[base];
            let r = if step > 1 { slice[base + 1] } else { l };
            let input = (l + r) * 0.015;
            let wl = self.run_channel(input, true, feedback, damp);
            slice[base] = clamp(l * dry_gain + wl * wet_gain);
            if step > 1 {
                let wr = self.run_channel(input, false, feedback, damp);
                slice[base + 1] = clamp(r * dry_gain + wr * wet_gain);
            }
        }
    }
}

#[inline(always)]
fn clamp(x: f32) -> f32 {
    x.max(-1.0).min(1.0)
}

fn make_combs(tunings: &[usize], extra: usize, scale: f64) -> Vec<Comb> {
    tunings
        .iter()
        .map(|&t| {
            let size = (((t + extra) as f64) * scale).round().max(1.0) as usize;
            Comb {
                buf: vec![0.0; size],
                index: 0,
                store: 0.0,
            }
        })
        .collect()
}

fn make_allpass(tunings: &[usize], extra: usize, scale: f64) -> Vec<Allpass> {
    tunings
        .iter()
        .map(|&t| {
            let size = (((t + extra) as f64) * scale).round().max(1.0) as usize;
            Allpass {
                buf: vec![0.0; size],
                index: 0,
            }
        })
        .collect()
}

// MARK: - C ABI

#[no_mangle]
pub extern "C" fn milyan_reverb_create() -> *mut ReverbDsp {
    Box::into_raw(Box::new(ReverbDsp::new()))
}

#[no_mangle]
pub unsafe extern "C" fn milyan_reverb_destroy(dsp: *mut ReverbDsp) {
    if !dsp.is_null() {
        drop(Box::from_raw(dsp));
    }
}

/// Trả về 1 nếu định dạng được hỗ trợ (Float32, 1-2 kênh), 0 nếu không.
#[no_mangle]
pub unsafe extern "C" fn milyan_reverb_prepare(
    dsp: *mut ReverbDsp,
    sample_rate: f64,
    channels: c_int,
    interleaved: c_int,
) -> c_int {
    if dsp.is_null() {
        return 0;
    }
    let ok = (*dsp).prepare(sample_rate, channels as usize, interleaved != 0);
    if ok {
        1
    } else {
        0
    }
}

#[no_mangle]
pub unsafe extern "C" fn milyan_reverb_process_planar(
    dsp: *mut ReverbDsp,
    left: *mut f32,
    right: *mut f32,
    frames: isize,
    wet: c_float,
    room: c_float,
    damping: c_float,
) {
    if dsp.is_null() || left.is_null() || frames <= 0 {
        return;
    }
    (*dsp).process_planar(
        left,
        right,
        frames as usize,
        wet,
        room,
        damping,
    );
}

#[no_mangle]
pub unsafe extern "C" fn milyan_reverb_process_interleaved(
    dsp: *mut ReverbDsp,
    data: *mut f32,
    frames: isize,
    channels: c_int,
    wet: c_float,
    room: c_float,
    damping: c_float,
) {
    if dsp.is_null() || data.is_null() || frames <= 0 {
        return;
    }
    (*dsp).process_interleaved(
        data,
        frames as usize,
        channels as usize,
        wet,
        room,
        damping,
    );
}
