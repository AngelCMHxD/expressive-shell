use crate::config::ShellConfig;
use crate::lock::{current_username, verify_pam_password};
use crate::theme::Palette;
use chrono::Local;
use fontdue::{Font, FontSettings};
use std::ffi::CString;
use std::io::{BufRead, BufReader};
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tracing::{info, warn};
use wayland_client::protocol::{
    wl_buffer::WlBuffer,
    wl_compositor::WlCompositor,
    wl_keyboard::{self, WlKeyboard},
    wl_output::WlOutput,
    wl_pointer::{self, WlPointer},
    wl_registry,
    wl_seat::{self, WlSeat},
    wl_shm::{self, WlShm},
    wl_shm_pool::WlShmPool,
    wl_surface::WlSurface,
};
use wayland_client::{Connection, Dispatch, QueueHandle, WEnum};
use wayland_protocols::ext::session_lock::v1::client::{
    ext_session_lock_manager_v1::ExtSessionLockManagerV1,
    ext_session_lock_surface_v1::{self, ExtSessionLockSurfaceV1},
    ext_session_lock_v1::{self, ExtSessionLockV1},
};
use xkbcommon::xkb;

enum AuthMsg {
    PamResult { ok: bool, msg: String },
    FingerprintMatch,
    FingerprintStatus {
        active: bool,
        is_error: bool,
    },
}

#[derive(Clone, Copy)]
struct DotEntry {
    shape_kind: u8,
    born_at: Instant,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum PowerAction {
    Suspend,
    Reboot,
    Poweroff,
}

impl PowerAction {
    fn index(self) -> usize {
        match self {
            PowerAction::Suspend => 0,
            PowerAction::Reboot => 1,
            PowerAction::Poweroff => 2,
        }
    }

    fn glyph(self) -> &'static str {
        match self {
            PowerAction::Suspend => "󰤄",
            PowerAction::Reboot => "󰜉",
            PowerAction::Poweroff => "󰐥",
        }
    }

    fn title(self) -> &'static str {
        match self {
            PowerAction::Suspend => "Sleep now?",
            PowerAction::Reboot => "Restart now?",
            PowerAction::Poweroff => "Shut down now?",
        }
    }

    fn confirm_label(self) -> &'static str {
        match self {
            PowerAction::Suspend => "Sleep",
            PowerAction::Reboot => "Restart",
            PowerAction::Poweroff => "Shut down",
        }
    }

    fn is_danger(self) -> bool {
        matches!(self, PowerAction::Poweroff)
    }

    fn run(self) {
        let arg = match self {
            PowerAction::Suspend => "suspend",
            PowerAction::Reboot => "reboot",
            PowerAction::Poweroff => "poweroff",
        };
        let _ = Command::new("systemctl")
            .arg(arg)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

struct LockSurface {
    global_name: u32,
    output: WlOutput,
    surface: WlSurface,
    lock_surface: ExtSessionLockSurfaceV1,
    width: u32,
    height: u32,
    configured: bool,
    bg_clear: Vec<u8>,
    bg_blur: Vec<u8>,
    bg_size: (u32, u32),
    snap_bg: Option<Vec<u8>>,
    scratch: Vec<u8>,
    shm_fd: Option<OwnedFd>,
    shm_ptr: *mut libc::c_void,
    shm_len: usize,
}

impl Drop for LockSurface {
    fn drop(&mut self) {
        if !self.shm_ptr.is_null() && self.shm_len > 0 {
            unsafe { libc::munmap(self.shm_ptr, self.shm_len) };
            self.shm_ptr = std::ptr::null_mut();
            self.shm_len = 0;
        }
    }
}

struct LockPalette {
    primary: [u8; 3],
    on_primary: [u8; 3],
    primary_container: [u8; 3],
    on_primary_container: [u8; 3],
    surface: [u8; 3],
    surface_container: [u8; 3],
    surface_container_high: [u8; 3],
    surface_container_highest: [u8; 3],
    on_surface: [u8; 3],
    on_surface_variant: [u8; 3],
    error: [u8; 3],
    outline_variant: [u8; 3],
}

impl LockPalette {
    fn from_palette(p: &Palette) -> Self {
        let parse = |h: &str, fb: [u8; 3]| -> [u8; 3] {
            let s = h.trim().trim_start_matches('#');
            if s.len() == 6
                && let (Ok(r), Ok(g), Ok(b)) = (
                    u8::from_str_radix(&s[0..2], 16),
                    u8::from_str_radix(&s[2..4], 16),
                    u8::from_str_radix(&s[4..6], 16),
                )
            {
                return [r, g, b];
            }
            fb
        };
        Self {
            primary: parse(&p.primary, [128, 213, 196]),
            on_primary: parse(&p.on_primary, [0, 55, 47]),
            primary_container: parse(&p.primary_container, [0, 80, 69]),
            on_primary_container: parse(&p.on_primary_container, [156, 242, 224]),
            surface: parse(&p.surface, [14, 21, 19]),
            surface_container: parse(&p.surface_container, [26, 33, 31]),
            surface_container_high: parse(&p.surface_container_high, [37, 43, 42]),
            surface_container_highest: parse(&p.surface_container_highest, [48, 54, 52]),
            on_surface: parse(&p.on_surface, [222, 228, 225]),
            on_surface_variant: parse(&p.on_surface_variant, [190, 201, 197]),
            error: parse(&p.error, [255, 180, 171]),
            outline_variant: parse(&p.outline_variant, [63, 73, 70]),
        }
    }
}

struct SessionLockState {
    manager: Option<ExtSessionLockManagerV1>,
    shm: Option<WlShm>,
    seat: Option<WlSeat>,
    keyboard: Option<WlKeyboard>,
    pointer: Option<WlPointer>,
    lock: Option<ExtSessionLockV1>,
    outputs: Vec<(u32, WlOutput)>,
    surfaces: Vec<LockSurface>,

    locked: bool,
    unlocked: bool,
    unlocking_at: Option<Instant>,
    failed: bool,
    opened_at: Instant,
    fade_in_started: bool,
    ui_t: f32,

    // XKB state
    xkb_ctx: xkb::Context,
    xkb_keymap: Option<xkb::Keymap>,
    xkb_state: Option<xkb::State>,

    // Pointer tracking
    pointer_x: f64,
    pointer_y: f64,
    pointer_surface_w: u32,
    pointer_surface_h: u32,
    pending_power: Option<(PowerAction, Instant)>,
    shown_power: Option<PowerAction>,
    confirm_t: f32,
    confirm_vel: f32,

    // UI state
    username: String,
    password: String,
    dots: Vec<DotEntry>,
    shape_counter: u8,
    checking: bool,
    error_text: String,
    is_error: bool,
    fp_active: bool,
    fp_is_error: bool,
    fp_shake_start: Option<Instant>,
    blur_t: f32,
    card_t: f32,
    card_scale: f32,
    card_scale_vel: f32,
    card_h_anim: f32,
    morph_t: f32,
    err_text_t: f32,
    shake_start: Option<Instant>,
    last_frame: Instant,
    dirty: bool,
    use_24h: bool,
    pal: LockPalette,
    font_bold: Option<Font>,
    font_medium: Option<Font>,
    font_regular: Option<Font>,
    font_mono: Option<Font>,
    wallpaper_path: String,
    desktop_snap: Option<(u32, u32, Vec<u8>)>,
    battery_pct: Option<u32>,
    battery_charging: bool,

    // Auth channels
    auth_tx: Sender<AuthMsg>,
    auth_rx: Receiver<AuthMsg>,
}

fn cached_fonts(font_sans: &str, font_mono: &str) -> (Option<Font>, Option<Font>, Option<Font>, Option<Font>) {
    use std::sync::{Mutex, OnceLock};
    struct Cache {
        key: String,
        bold: Option<Font>,
        medium: Option<Font>,
        regular: Option<Font>,
        mono: Option<Font>,
    }
    static CACHE: OnceLock<Mutex<Option<Cache>>> = OnceLock::new();
    let key = format!("{font_sans}|{font_mono}");
    let mutex = CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(g) = mutex.lock()
        && let Some(ref c) = *g
        && c.key == key
    {
        return (c.bold.clone(), c.medium.clone(), c.regular.clone(), c.mono.clone());
    }
    let bold = load_font_via_fc(&format!("{font_sans}:weight=bold"))
        .or_else(|| load_font_via_fc("sans-serif:weight=bold"));
    let medium = load_font_via_fc(&format!("{font_sans}:weight=medium"))
        .or_else(|| load_font_via_fc(font_sans));
    let regular = load_font_via_fc(font_sans).or_else(|| load_font_via_fc("sans-serif"));
    let mono = load_font_via_fc(font_mono).or_else(|| load_font_via_fc("JetBrainsMono Nerd Font"));
    if let Ok(mut g) = mutex.lock() {
        *g = Some(Cache {
            key,
            bold: bold.clone(),
            medium: medium.clone(),
            regular: regular.clone(),
            mono: mono.clone(),
        });
    }
    (bold, medium, regular, mono)
}

fn load_font_via_fc(pattern: &str) -> Option<Font> {
    let out = Command::new("fc-match")
        .args(["-f", "%{file}", pattern])
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let path = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let bytes = std::fs::read(path).ok()?;
    Font::from_bytes(bytes, FontSettings::default()).ok()
}

fn read_battery_info() -> (Option<u32>, bool) {
    let Ok(entries) = std::fs::read_dir("/sys/class/power_supply") else {
        return (None, false);
    };
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if name.starts_with("BAT") {
            let pct = std::fs::read_to_string(entry.path().join("capacity"))
                .ok()
                .and_then(|r| r.trim().parse::<u32>().ok())
                .map(|v| v.min(100));
            let charging = std::fs::read_to_string(entry.path().join("status"))
                .ok()
                .map(|s| {
                    let low = s.trim().to_ascii_lowercase();
                    low == "charging" || low == "full"
                })
                .unwrap_or(false);
            return (pct, charging);
        }
    }
    (None, false)
}

fn fast_box_blur(src: &[u8], w: usize, h: usize, radius: usize) -> Vec<u8> {
    let mut tmp = vec![0u8; src.len()];
    let mut dst = vec![0u8; src.len()];
    let diam = (radius * 2 + 1) as u32;
    for y in 0..h {
        let (mut sr, mut sg, mut sb) = (0u32, 0u32, 0u32);
        let first = y * w * 4;
        sr += src[first] as u32 * radius as u32;
        sg += src[first + 1] as u32 * radius as u32;
        sb += src[first + 2] as u32 * radius as u32;
        for x in 0..=radius {
            let idx = (y * w + x.min(w - 1)) * 4;
            sr += src[idx] as u32;
            sg += src[idx + 1] as u32;
            sb += src[idx + 2] as u32;
        }
        for x in 0..w {
            let oi = (y * w + x) * 4;
            tmp[oi] = (sr / diam) as u8;
            tmp[oi + 1] = (sg / diam) as u8;
            tmp[oi + 2] = (sb / diam) as u8;
            tmp[oi + 3] = 255;
            let ri = (y * w + x.saturating_sub(radius)) * 4;
            let ai = (y * w + (x + radius + 1).min(w - 1)) * 4;
            sr = sr + src[ai] as u32 - src[ri] as u32;
            sg = sg + src[ai + 1] as u32 - src[ri + 1] as u32;
            sb = sb + src[ai + 2] as u32 - src[ri + 2] as u32;
        }
    }
    for x in 0..w {
        let (mut sr, mut sg, mut sb) = (0u32, 0u32, 0u32);
        let first = x * 4;
        sr += tmp[first] as u32 * radius as u32;
        sg += tmp[first + 1] as u32 * radius as u32;
        sb += tmp[first + 2] as u32 * radius as u32;
        for y in 0..=radius {
            let idx = (y.min(h - 1) * w + x) * 4;
            sr += tmp[idx] as u32;
            sg += tmp[idx + 1] as u32;
            sb += tmp[idx + 2] as u32;
        }
        for y in 0..h {
            let oi = (y * w + x) * 4;
            dst[oi] = (sr / diam) as u8;
            dst[oi + 1] = (sg / diam) as u8;
            dst[oi + 2] = (sb / diam) as u8;
            dst[oi + 3] = 255;
            let ri = (y.saturating_sub(radius) * w + x) * 4;
            let ai = ((y + radius + 1).min(h - 1) * w + x) * 4;
            sr = sr + tmp[ai] as u32 - tmp[ri] as u32;
            sg = sg + tmp[ai + 1] as u32 - tmp[ri + 1] as u32;
            sb = sb + tmp[ai + 2] as u32 - tmp[ri + 2] as u32;
        }
    }
    dst
}

fn prepare_wallpaper_bg(path: &str, w: u32, h: u32, fallback: [u8; 3]) -> (Vec<u8>, Vec<u8>) {
    let pixel_count = (w as usize) * (h as usize) * 4;
    let scrim_inv = 1.0 - 0.44f32;
    if !path.is_empty()
        && Path::new(path).is_file()
        && let Ok(img) = image::open(path)
    {
        let resized = img.resize_to_fill(w, h, image::imageops::FilterType::Triangle);
        let rgba = resized.to_rgba8();
        let mut clear = Vec::with_capacity(pixel_count);
        for px in rgba.pixels() {
            // Pre-bake BGRA + 0.44 atmospheric scrim so animation frames skip fill_scrim
            clear.push((px[2] as f32 * scrim_inv) as u8);
            clear.push((px[1] as f32 * scrim_inv) as u8);
            clear.push((px[0] as f32 * scrim_inv) as u8);
            clear.push(255);
        }
        let bw = (w / 4).max(1);
        let bh = (h / 4).max(1);
        let small = image::imageops::resize(&rgba, bw, bh, image::imageops::FilterType::Triangle);
        let mut small_bgra = Vec::with_capacity((bw * bh * 4) as usize);
        for px in small.pixels() {
            small_bgra.push((px[2] as f32 * scrim_inv) as u8);
            small_bgra.push((px[1] as f32 * scrim_inv) as u8);
            small_bgra.push((px[0] as f32 * scrim_inv) as u8);
            small_bgra.push(255);
        }
        let b1 = fast_box_blur(&small_bgra, bw as usize, bh as usize, 6);
        let b2 = fast_box_blur(&b1, bw as usize, bh as usize, 6);
        let blur_img = image::RgbaImage::from_raw(bw, bh, b2).unwrap_or(small);
        let blur_full =
            image::imageops::resize(&blur_img, w, h, image::imageops::FilterType::Triangle);
        return (clear, blur_full.into_raw());
    }

    let mut solid = Vec::with_capacity(pixel_count);
    for _ in 0..(w as usize * h as usize) {
        solid.push((fallback[2] as f32 * scrim_inv) as u8);
        solid.push((fallback[1] as f32 * scrim_inv) as u8);
        solid.push((fallback[0] as f32 * scrim_inv) as u8);
        solid.push(255);
    }
    (solid.clone(), solid)
}

#[inline]
fn blend_px(buf: &mut [u8], idx: usize, rgb: [u8; 3], alpha: f32) {
    let inv = 1.0 - alpha;
    buf[idx] = (buf[idx] as f32 * inv + rgb[2] as f32 * alpha) as u8;
    buf[idx + 1] = (buf[idx + 1] as f32 * inv + rgb[1] as f32 * alpha) as u8;
    buf[idx + 2] = (buf[idx + 2] as f32 * inv + rgb[0] as f32 * alpha) as u8;
    buf[idx + 3] = 255;
}

fn blend_backgrounds_into(out: &mut Vec<u8>, clear: &[u8], blur: &[u8], t: f32) {
    if out.len() != clear.len() {
        out.resize(clear.len(), 255);
    }
    if t <= 0.01 {
        out.copy_from_slice(clear);
        return;
    }
    if t >= 0.99 {
        out.copy_from_slice(blur);
        return;
    }
    let ti = (t * 256.0).round() as u32;
    let invi = 256 - ti;
    for i in (0..clear.len()).step_by(4) {
        out[i] = ((clear[i] as u32 * invi + blur[i] as u32 * ti) >> 8) as u8;
        out[i + 1] = ((clear[i + 1] as u32 * invi + blur[i + 1] as u32 * ti) >> 8) as u8;
        out[i + 2] = ((clear[i + 2] as u32 * invi + blur[i + 2] as u32 * ti) >> 8) as u8;
        out[i + 3] = 255;
    }
}

/// Center a single icon glyph by its actual rasterized bounding box (fixes Nerd Font offset).
fn draw_glyph_centered(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    font: &Font,
    ch: char,
    px_size: f32,
    center_x: f32,
    center_y: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let (metrics, bitmap) = font.rasterize(ch, px_size);
    if metrics.width == 0 || metrics.height == 0 {
        return;
    }
    let gx = (center_x - metrics.width as f32 * 0.5).round() as i32;
    let gy = (center_y - metrics.height as f32 * 0.5).round() as i32;
    for row in 0..metrics.height {
        let py = gy + row as i32;
        if py < 0 || py >= bh {
            continue;
        }
        for col in 0..metrics.width {
            let px = gx + col as i32;
            if px < 0 || px >= bw {
                continue;
            }
            let cov = bitmap[row * metrics.width + col] as f32 / 255.0;
            if cov > 0.01 {
                blend_px(buf, ((py * bw + px) * 4) as usize, rgb, alpha * cov);
            }
        }
    }
}

fn draw_rounded_rect(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    radius: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let x0 = x.max(0);
    let y0 = y.max(0);
    let x1 = (x + w).min(bw);
    let y1 = (y + h).min(bh);
    let r = radius.min(w as f32 * 0.5).min(h as f32 * 0.5);
    let cx_l = x as f32 + r;
    let cx_r = (x + w) as f32 - r;
    let cy_t = y as f32 + r;
    let cy_b = (y + h) as f32 - r;
    for py in y0..y1 {
        let fy = py as f32 + 0.5;
        for px in x0..x1 {
            let fx = px as f32 + 0.5;
            let dx = if fx < cx_l {
                cx_l - fx
            } else if fx > cx_r {
                fx - cx_r
            } else {
                0.0
            };
            let dy = if fy < cy_t {
                cy_t - fy
            } else if fy > cy_b {
                fy - cy_b
            } else {
                0.0
            };
            let dist = (dx * dx + dy * dy).sqrt();
            if dist <= r + 0.5 {
                let aa = (r + 0.5 - dist).clamp(0.0, 1.0);
                blend_px(buf, ((py * bw + px) * 4) as usize, rgb, alpha * aa);
            }
        }
    }
}

fn draw_rounded_border(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    radius: f32,
    thickness: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let x0 = (x - 1).max(0);
    let y0 = (y - 1).max(0);
    let x1 = (x + w + 1).min(bw);
    let y1 = (y + h + 1).min(bh);
    let r = radius.min(w as f32 * 0.5).min(h as f32 * 0.5);
    let cx_l = x as f32 + r;
    let cx_r = (x + w) as f32 - r;
    let cy_t = y as f32 + r;
    let cy_b = (y + h) as f32 - r;
    for py in y0..y1 {
        let fy = py as f32 + 0.5;
        for px in x0..x1 {
            let fx = px as f32 + 0.5;
            let dx = if fx < cx_l {
                cx_l - fx
            } else if fx > cx_r {
                fx - cx_r
            } else {
                0.0
            };
            let dy = if fy < cy_t {
                cy_t - fy
            } else if fy > cy_b {
                fy - cy_b
            } else {
                0.0
            };
            let dist = if dx > 0.0 || dy > 0.0 {
                (dx * dx + dy * dy).sqrt() - r
            } else {
                let d_left = fx - x as f32;
                let d_right = (x + w) as f32 - fx;
                let d_top = fy - y as f32;
                let d_bot = (y + h) as f32 - fy;
                -d_left.min(d_right).min(d_top).min(d_bot)
            };
            if dist <= 0.5 && dist >= -thickness - 0.5 {
                let outer_aa = (0.5 - dist).clamp(0.0, 1.0);
                let inner_aa = (dist + thickness + 0.5).clamp(0.0, 1.0);
                blend_px(
                    buf,
                    ((py * bw + px) * 4) as usize,
                    rgb,
                    alpha * outer_aa * inner_aa,
                );
            }
        }
    }
}

fn draw_circle(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    cx: f32,
    cy: f32,
    r: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let x0 = (cx - r - 1.0).floor().max(0.0) as i32;
    let y0 = (cy - r - 1.0).floor().max(0.0) as i32;
    let x1 = (cx + r + 1.0).ceil().min(bw as f32) as i32;
    let y1 = (cy + r + 1.0).ceil().min(bh as f32) as i32;
    for py in y0..y1 {
        let dy = (py as f32 + 0.5) - cy;
        for px in x0..x1 {
            let dx = (px as f32 + 0.5) - cx;
            let dist = (dx * dx + dy * dy).sqrt();
            if dist <= r + 0.5 {
                let aa = (r + 0.5 - dist).clamp(0.0, 1.0);
                blend_px(buf, ((py * bw + px) * 4) as usize, rgb, alpha * aa);
            }
        }
    }
}

/// Draw one of the 5 M3E shape-morphing password glyphs using polar radial SDF.
fn draw_m3e_shape(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    cx: f32,
    cy: f32,
    kind: u8,
    scale: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let bound = (8.5 * scale).ceil() as i32;
    let x0 = (cx as i32 - bound).max(0);
    let y0 = (cy as i32 - bound).max(0);
    let x1 = (cx as i32 + bound).min(bw);
    let y1 = (cy as i32 + bound).min(bh);
    for py in y0..y1 {
        let dy = (py as f32 + 0.5) - cy;
        for px in x0..x1 {
            let dx = (px as f32 + 0.5) - cx;
            let d = (dx * dx + dy * dy).sqrt();
            let t = dy.atan2(dx);
            let r_target = match kind % 5 {
                0 => 5.4 + 1.9 * (4.0 * t).cos(),
                1 => {
                    let c = t.cos().abs();
                    let s = t.sin().abs();
                    6.8 / (c.powf(1.45) + s.powf(1.45)).powf(1.0 / 1.45)
                }
                2 => 5.7 + 1.3 * (6.0 * t).cos(),
                3 => 5.5 + 1.7 * (3.0 * t - std::f32::consts::FRAC_PI_2).cos(),
                _ => {
                    let c = t.cos().abs();
                    let s = t.sin().abs();
                    6.2 / (c.powi(4) + s.powi(4)).powf(0.25)
                }
            } * scale;
            if d <= r_target + 0.6 {
                let aa = (r_target + 0.6 - d).clamp(0.0, 1.0);
                blend_px(buf, ((py * bw + px) * 4) as usize, rgb, alpha * aa);
            }
        }
    }
}

fn measure_text(font: &Font, text: &str, px_size: f32) -> f32 {
    let mut w = 0.0f32;
    for ch in text.chars() {
        let (m, _) = font.rasterize(ch, px_size);
        w += m.advance_width;
    }
    w
}

fn draw_text(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    font: &Font,
    text: &str,
    px_size: f32,
    start_x: f32,
    baseline_y: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let mut pen_x = start_x;
    for ch in text.chars() {
        let (metrics, bitmap) = font.rasterize(ch, px_size);
        let gx = (pen_x + metrics.xmin as f32).round() as i32;
        let gy = (baseline_y - metrics.height as f32 - metrics.ymin as f32).round() as i32;
        for row in 0..metrics.height {
            let py = gy + row as i32;
            if py < 0 || py >= bh {
                continue;
            }
            for col in 0..metrics.width {
                let px = gx + col as i32;
                if px < 0 || px >= bw {
                    continue;
                }
                let cov = bitmap[row * metrics.width + col] as f32 / 255.0;
                if cov > 0.01 {
                    blend_px(buf, ((py * bw + px) * 4) as usize, rgb, alpha * cov);
                }
            }
        }
        pen_x += metrics.advance_width;
    }
}

fn draw_text_centered(
    buf: &mut [u8],
    bw: i32,
    bh: i32,
    font: &Font,
    text: &str,
    px_size: f32,
    center_x: f32,
    baseline_y: f32,
    rgb: [u8; 3],
    alpha: f32,
) {
    let total_w = measure_text(font, text, px_size);
    draw_text(
        buf,
        bw,
        bh,
        font,
        text,
        px_size,
        center_x - total_w * 0.5,
        baseline_y,
        rgb,
        alpha,
    );
}

fn create_shm_memfd(size: usize) -> Option<OwnedFd> {
    let name = CString::new("expd-lock").ok()?;
    let fd = unsafe { libc::memfd_create(name.as_ptr(), libc::MFD_CLOEXEC) };
    if fd < 0 {
        return None;
    }
    let file = unsafe { std::fs::File::from_raw_fd(fd) };
    file.set_len(size as u64).ok()?;
    Some(file.into())
}

fn power_pill_rect(bw: i32, bh: i32, idx: usize) -> (i32, i32, i32, i32) {
    let size = 40;
    let spacing = 10;
    let right_margin = 28;
    let bottom_margin = 24;
    let total_w = 3 * size + 2 * spacing;
    let start_x = bw - right_margin - total_w;
    let y = bh - bottom_margin - size;
    (start_x + (idx as i32) * (size + spacing), y, size, size)
}

fn confirm_popup_rects(bw: i32, bh: i32, action: PowerAction) -> ((i32, i32, i32, i32), (i32, i32, i32, i32), (i32, i32, i32, i32)) {
    let (px, py, ps, _) = power_pill_rect(bw, bh, action.index());
    let bub_w = 210;
    let bub_h = 84;
    let bub_x = (px + ps - bub_w).max(12);
    let bub_y = py - bub_h - 12;
    let btn_y = bub_y + 42;
    let btn_h = 30;
    let btn_gap = 8;
    let btn_w = (bub_w - 24 - btn_gap) / 2;
    let cancel_rect = (bub_x + 12, btn_y, btn_w, btn_h);
    let ok_rect = (bub_x + 12 + btn_w + btn_gap, btn_y, btn_w, btn_h);
    ((bub_x, bub_y, bub_w, bub_h), cancel_rect, ok_rect)
}

fn hit_rect(mx: i32, my: i32, r: (i32, i32, i32, i32)) -> bool {
    mx >= r.0 && mx <= r.0 + r.2 && my >= r.1 && my <= r.1 + r.3
}

fn render_lock_surface(
    ls: &mut LockSurface,
    shm: &WlShm,
    qh: &QueueHandle<LockApp>,
    state: &SessionLockState,
) {
    let w = ls.width;
    let h = ls.height;
    if w == 0 || h == 0 {
        return;
    }
    if ls.bg_size != (w, h) {
        let (clear, blur) = prepare_wallpaper_bg(&state.wallpaper_path, w, h, state.pal.surface);
        ls.bg_clear = clear;
        ls.bg_blur = blur;
        ls.bg_size = (w, h);
        if let Some((sw, sh, ref raw)) = state.desktop_snap {
            if sw == w && sh == h && raw.len() == (w as usize * h as usize * 4) {
                ls.snap_bg = Some(raw.clone());
            } else if let Some(img) = image::RgbaImage::from_raw(sw, sh, raw.clone()) {
                let resized =
                    image::imageops::resize(&img, w, h, image::imageops::FilterType::Triangle);
                ls.snap_bg = Some(resized.into_raw());
            }
        }
    }

    let bw = w as i32;
    let bh = h as i32;
    let cx = w as f32 * 0.5;

    let ua = state.ui_t.clamp(0.0, 1.0);
    let mut frame = std::mem::take(&mut ls.scratch);
    if state.unlocking_at.is_none() && ua < 0.99 && let Some(ref snap) = ls.snap_bg {
        blend_backgrounds_into(&mut frame, snap, &ls.bg_clear, ua);
    } else {
        blend_backgrounds_into(&mut frame, &ls.bg_clear, &ls.bg_blur, state.blur_t * ua);
        if state.unlocking_at.is_none() && ua >= 0.99 && let Some(mut snap) = ls.snap_bg.take() {
            snap.fill(0);
        }
    }

    // ── Top-right status readout (battery icon + percentage) ──
    if let Some(pct) = state.battery_pct {
        let label = format!("{pct}%");
        let text_w = state
            .font_bold
            .as_ref()
            .map(|f| measure_text(f, &label, 13.0))
            .unwrap_or(28.0);
        let right_edge = bw - 26;
        let top_y = 22;
        let text_x = right_edge as f32 - text_w;
        if let Some(ref f_bold) = state.font_bold {
            draw_text(
                &mut frame,
                bw,
                bh,
                f_bold,
                &label,
                13.0,
                text_x,
                top_y as f32 + 12.5,
                state.pal.on_surface,
                0.96 * ua,
            );
        }
        // Battery outline (23x12) + terminal cap (2x5) + fill
        let bat_x = text_x as i32 - 6 - 27;
        let bat_y = top_y + 2;
        draw_rounded_border(
            &mut frame,
            bw,
            bh,
            bat_x,
            bat_y,
            23,
            12,
            3.5,
            1.35,
            state.pal.on_surface,
            0.88 * ua,
        );
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            bat_x + 24,
            bat_y + 4,
            2,
            5,
            1.0,
            state.pal.on_surface,
            0.88 * ua,
        );
        let fill_frac = (pct as f32 / 100.0).clamp(0.0, 1.0);
        let fill_w = ((23.0 - 4.2) * fill_frac).max(2.0).round() as i32;
        let fill_col = if state.battery_charging {
            [76, 217, 102]
        } else if pct <= 20 {
            [255, 115, 107]
        } else {
            state.pal.primary
        };
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            bat_x + 2,
            bat_y + 2,
            fill_w,
            8,
            2.0,
            fill_col,
            0.94 * ua,
        );
    }

    // ── Top: Pulsing fingerprint icon (shakes red on failed attempt, zero text) & Giant M3E Clock & Date (y = 14%) ──
    let clock_lift = ((1.0 - ua) * 18.0).round();
    let clock_top_y = (h as f32 * 0.14).round() + clock_lift;
    if state.fp_active
        && let Some(ref f_mono) = state.font_mono
    {
        let phase = state.opened_at.elapsed().as_secs_f32() * std::f32::consts::TAU / 2.2;
        let fp_alpha = if state.fp_is_error {
            0.96
        } else {
            0.45 + 0.55 * (0.5 + 0.5 * phase.sin())
        };
        let fp_col = if state.fp_is_error {
            state.pal.error
        } else {
            state.pal.primary
        };
        let (shake_dx, bump_px) = if let Some(t0) = state.fp_shake_start {
            let s = t0.elapsed().as_secs_f32();
            if s < 0.42 {
                let env = 1.0 - s / 0.42;
                let dx = (s * 46.0).sin() * env * 7.0;
                let bump = (s * std::f32::consts::PI / 0.42).sin() * 4.0;
                (dx, bump)
            } else {
                (0.0, 0.0)
            }
        } else {
            (0.0, 0.0)
        };
        if let Some(ch) = "󰈷".chars().next() {
            draw_glyph_centered(
                &mut frame,
                bw,
                bh,
                f_mono,
                ch,
                28.0 + bump_px,
                cx + shake_dx,
                clock_top_y + 14.0,
                fp_col,
                fp_alpha * ua,
            );
        }
    }

    let now = Local::now();
    let time_str = if state.use_24h {
        now.format("%H:%M").to_string()
    } else {
        now.format("%-I:%M").to_string()
    };
    let date_str = now.format("%A, %B %-d").to_string();

    if let Some(ref f_bold) = state.font_bold {
        draw_text_centered(
            &mut frame,
            bw,
            bh,
            f_bold,
            &time_str,
            84.0,
            cx,
            clock_top_y + 114.0,
            state.pal.on_surface,
            0.98 * ua,
        );
    }
    if let Some(ref f_med) = state.font_medium.as_ref().or(state.font_regular.as_ref()) {
        draw_text_centered(
            &mut frame,
            bw,
            bh,
            f_med,
            &date_str,
            16.0,
            cx,
            clock_top_y + 144.0,
            state.pal.on_surface_variant,
            0.92 * ua,
        );
    }

    // ── Middle: Frosted M3E Unlock Card (spring scale + error shake) ──
    if state.card_t * ua > 0.01 {
        let a = (state.card_t * ua).clamp(0.0, 1.0);
        let sc = state.card_scale.clamp(0.75, 1.12);
        let base_w = 340.0f32;
        let base_h = state.card_h_anim;
        let card_w = (base_w * sc).round() as i32;
        let card_h = (base_h * sc).round() as i32;
        let shake_dx = if let Some(t0) = state.shake_start {
            let s = t0.elapsed().as_secs_f32();
            if s < 0.36 {
                ((s * 42.0).sin() * (1.0 - s / 0.36) * 12.0).round() as i32
            } else {
                0
            }
        } else {
            0
        };
        let card_x = (bw - card_w) / 2 + shake_dx;
        let card_y = (bh - card_h) / 2 + ((1.0 - sc) * 26.0).round() as i32;
        let card_cx = card_x as f32 + card_w as f32 * 0.5;
        let card_r = 28.0 * sc;

        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            card_x,
            card_y,
            card_w,
            card_h,
            card_r,
            state.pal.surface_container,
            0.86 * a,
        );
        let card_border = if state.is_error {
            state.pal.error
        } else {
            state.pal.outline_variant
        };
        draw_rounded_border(
            &mut frame,
            bw,
            bh,
            card_x,
            card_y,
            card_w,
            card_h,
            card_r,
            1.0,
            card_border,
            0.7 * a,
        );

        // User avatar + name row
        let initial = state
            .username
            .chars()
            .next()
            .map(|c| c.to_uppercase().to_string())
            .unwrap_or_else(|| "U".to_string());
        let name_w = state
            .font_bold
            .as_ref()
            .map(|f| measure_text(f, &state.username, 14.0))
            .unwrap_or(40.0);
        let row_w = 34.0 + 10.0 + name_w;
        let row_x = card_cx - row_w * 0.5;
        let av_cy = card_y as f32 + 35.0;
        draw_circle(
            &mut frame,
            bw,
            bh,
            row_x + 17.0,
            av_cy,
            17.0,
            state.pal.primary_container,
            a,
        );
        if let Some(ref f_bold) = state.font_bold {
            draw_text_centered(
                &mut frame,
                bw,
                bh,
                f_bold,
                &initial,
                15.0,
                row_x + 17.0,
                av_cy + 5.5,
                state.pal.on_primary_container,
                a,
            );
            draw_text(
                &mut frame,
                bw,
                bh,
                f_bold,
                &state.username,
                14.0,
                row_x + 44.0,
                av_cy + 5.0,
                state.pal.on_surface,
                a,
            );
        }

        // Pill password input (morphs radius smoothly & concentrically with submit button)
        let pill_x = card_x + 18;
        let pill_y = card_y + 66;
        let pill_w = (card_w - 36).max(120);
        let pill_h = 46;
        let pill_r = 23.0 + (14.0 - 23.0) * state.morph_t;
        let pill_bg = if state.is_error {
            state.pal.error
        } else {
            state.pal.surface_container_high
        };
        let pill_bg_a = if state.is_error { 0.16 * a } else { 0.96 * a };
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            pill_x,
            pill_y,
            pill_w,
            pill_h,
            pill_r,
            pill_bg,
            pill_bg_a,
        );
        let pill_border = if state.is_error {
            state.pal.error
        } else {
            state.pal.primary
        };
        draw_rounded_border(
            &mut frame,
            bw,
            bh,
            pill_x,
            pill_y,
            pill_w,
            pill_h,
            pill_r,
            1.5,
            pill_border,
            a,
        );

        // Dots / placeholder (smooth crossfade between checking, error, and prompt)
        let dots_cy = pill_y as f32 + pill_h as f32 * 0.5;
        if let Some(ref f_reg) = state.font_regular {
            if state.morph_t > 0.02 {
                draw_text_centered(
                    &mut frame,
                    bw,
                    bh,
                    f_reg,
                    "Verifying…",
                    13.0,
                    card_cx,
                    dots_cy + 4.5,
                    state.pal.primary,
                    a * state.morph_t,
                );
            }
            if state.dots.is_empty() && state.morph_t < 0.98 {
                let ph_a = a * (1.0 - state.morph_t);
                let ph = if state.is_error {
                    "Try again..."
                } else {
                    "Enter password..."
                };
                let ph_col = if state.is_error {
                    state.pal.error
                } else {
                    state.pal.on_surface_variant
                };
                draw_text_centered(
                    &mut frame,
                    bw,
                    bh,
                    f_reg,
                    ph,
                    13.0,
                    card_cx,
                    dots_cy + 4.5,
                    ph_col,
                    ph_a,
                );
            }
        }
        if !state.dots.is_empty() && state.morph_t < 0.98 {
            let dot_a = a * (1.0 - state.morph_t);
            let max_show = 16usize;
            let start_idx = state.dots.len().saturating_sub(max_show);
            let slice = &state.dots[start_idx..];
            let spacing = 13.5f32;
            let total_w = (slice.len().saturating_sub(1)) as f32 * spacing;
            let start_x = card_cx - total_w * 0.5;
            for (i, d) in slice.iter().enumerate() {
                let age_ms = d.born_at.elapsed().as_millis();
                let dx = start_x + i as f32 * spacing;
                if age_ms < 340 {
                    let pop = ((age_ms as f32 / 120.0).min(1.0)).powf(0.6);
                    draw_m3e_shape(
                        &mut frame,
                        bw,
                        bh,
                        dx,
                        dots_cy,
                        d.shape_kind,
                        pop,
                        state.pal.primary,
                        dot_a,
                    );
                } else {
                    draw_circle(
                        &mut frame,
                        bw,
                        bh,
                        dx,
                        dots_cy,
                        3.5,
                        state.pal.on_surface,
                        dot_a,
                    );
                }
            }
        }

        // Submit button (right side inside pill, smooth radius morph)
        let sub_x = pill_x + pill_w - 6 - 34;
        let sub_y = pill_y + 6;
        let sub_r = 17.0 + (10.0 - 17.0) * state.morph_t;
        let sub_bg = if state.is_error {
            state.pal.error
        } else if !state.password.is_empty() || state.checking {
            state.pal.primary
        } else {
            state.pal.surface_container_highest
        };
        draw_rounded_rect(&mut frame, bw, bh, sub_x, sub_y, 34, 34, sub_r, sub_bg, a);
        if let Some(ref f_mono) = state.font_mono {
            let icon_ch = if state.is_error { '󰀦' } else { '󰁔' };
            let ic_col = if state.is_error {
                state.pal.surface
            } else if !state.password.is_empty() || state.checking {
                state.pal.on_primary
            } else {
                state.pal.on_surface_variant
            };
            draw_glyph_centered(
                &mut frame,
                bw,
                bh,
                f_mono,
                icon_ch,
                16.0,
                sub_x as f32 + 17.0,
                sub_y as f32 + 17.0,
                ic_col,
                a,
            );
        }

        // Error text inside card (smooth fade in/out)
        if state.err_text_t > 0.02 && !state.error_text.is_empty() && let Some(ref f_reg) = state.font_regular {
            draw_text_centered(
                &mut frame,
                bw,
                bh,
                f_reg,
                &state.error_text,
                11.0,
                card_cx,
                pill_y as f32 + pill_h as f32 + 24.0,
                state.pal.error,
                a * state.err_text_t,
            );
        }
    }

    // ── Bottom-right circular power icon pills (with animated confirmation dialog) ──
    let mx = state.pointer_x as i32;
    let my = state.pointer_y as i32;
    for action in [
        PowerAction::Suspend,
        PowerAction::Reboot,
        PowerAction::Poweroff,
    ] {
        let r = power_pill_rect(bw, bh, action.index());
        let (px, py, ps, _) = r;
        let hovered = hit_rect(mx, my, r);
        let confirming = state.pending_power.is_some_and(|(a, _)| a == action);
        let bg = if confirming || hovered {
            if action.is_danger() {
                state.pal.error
            } else {
                state.pal.primary_container
            }
        } else {
            state.pal.surface_container_high
        };
        let pill_rad = if confirming { 14.0 } else { 20.0 };
        draw_rounded_rect(&mut frame, bw, bh, px, py, ps, ps, pill_rad, bg, 0.9 * ua);
        draw_rounded_border(
            &mut frame,
            bw,
            bh,
            px,
            py,
            ps,
            ps,
            pill_rad,
            if confirming { 1.5 } else { 1.0 },
            if confirming && action.is_danger() {
                state.pal.error
            } else if confirming {
                state.pal.primary
            } else {
                state.pal.outline_variant
            },
            0.75 * ua,
        );
        if let Some(ref f_mono) = state.font_mono {
            let fg = if (confirming || hovered) && action.is_danger() {
                state.pal.surface
            } else {
                state.pal.on_surface
            };
            if let Some(ch) = action.glyph().chars().next() {
                draw_glyph_centered(
                    &mut frame,
                    bw,
                    bh,
                    f_mono,
                    ch,
                    17.0,
                    px as f32 + ps as f32 * 0.5,
                    py as f32 + ps as f32 * 0.5,
                    fg,
                    0.96 * ua,
                );
            }
        }
    }

    // Animated confirmation dialog card above active power pill
    if state.confirm_t > 0.02
        && let Some(action) = state.shown_power
    {
        let ca = state.confirm_t.clamp(0.0, 1.0);
        let lift = ((1.0 - state.confirm_t.min(1.1)) * 14.0).round() as i32;
        let (bub, cancel_r, ok_r) = confirm_popup_rects(bw, bh, action);
        let bx = bub.0;
        let by = bub.1 + lift;
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            bx,
            by,
            bub.2,
            bub.3,
            18.0,
            state.pal.surface_container,
            0.94 * ca,
        );
        draw_rounded_border(
            &mut frame,
            bw,
            bh,
            bx,
            by,
            bub.2,
            bub.3,
            18.0,
            1.0,
            if action.is_danger() {
                state.pal.error
            } else {
                state.pal.outline_variant
            },
            0.75 * ca,
        );
        if let Some(ref f_bold) = state.font_bold {
            draw_text_centered(
                &mut frame,
                bw,
                bh,
                f_bold,
                action.title(),
                13.0,
                bx as f32 + bub.2 as f32 * 0.5,
                by as f32 + 26.0,
                state.pal.on_surface,
                ca,
            );
        }
        // Cancel button
        let cancel_hov = hit_rect(mx, my, (cancel_r.0, cancel_r.1 + lift, cancel_r.2, cancel_r.3));
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            cancel_r.0,
            cancel_r.1 + lift,
            cancel_r.2,
            cancel_r.3,
            15.0,
            if cancel_hov {
                state.pal.surface_container_highest
            } else {
                state.pal.surface_container_high
            },
            ca,
        );
        if let Some(ref f_med) = state.font_medium.as_ref().or(state.font_regular.as_ref()) {
            draw_text_centered(
                &mut frame,
                bw,
                bh,
                f_med,
                "Cancel",
                12.0,
                cancel_r.0 as f32 + cancel_r.2 as f32 * 0.5,
                cancel_r.1 as f32 + lift as f32 + 19.5,
                state.pal.on_surface,
                ca,
            );
        }
        // Confirm button
        let ok_hov = hit_rect(mx, my, (ok_r.0, ok_r.1 + lift, ok_r.2, ok_r.3));
        let ok_bg = if action.is_danger() {
            state.pal.error
        } else {
            state.pal.primary
        };
        draw_rounded_rect(
            &mut frame,
            bw,
            bh,
            ok_r.0,
            ok_r.1 + lift,
            ok_r.2,
            ok_r.3,
            15.0,
            ok_bg,
            if ok_hov { 1.0 * ca } else { 0.88 * ca },
        );
        if let Some(ref f_bold) = state.font_bold {
            draw_text_centered(
                &mut frame,
                bw,
                bh,
                f_bold,
                action.confirm_label(),
                12.0,
                ok_r.0 as f32 + ok_r.2 as f32 * 0.5,
                ok_r.1 as f32 + lift as f32 + 19.5,
                if action.is_danger() {
                    state.pal.surface
                } else {
                    state.pal.on_primary
                },
                ca,
            );
        }
    }

    let byte_len = frame.len();
    if ls.shm_len != byte_len || ls.shm_ptr.is_null() {
        if !ls.shm_ptr.is_null() && ls.shm_len > 0 {
            unsafe { libc::munmap(ls.shm_ptr, ls.shm_len) };
            ls.shm_ptr = std::ptr::null_mut();
            ls.shm_len = 0;
        }
        if let Some(fd) = create_shm_memfd(byte_len) {
            let ptr = unsafe {
                libc::mmap(
                    std::ptr::null_mut(),
                    byte_len,
                    libc::PROT_READ | libc::PROT_WRITE,
                    libc::MAP_SHARED,
                    fd.as_raw_fd(),
                    0,
                )
            };
            if ptr != libc::MAP_FAILED {
                ls.shm_fd = Some(fd);
                ls.shm_ptr = ptr;
                ls.shm_len = byte_len;
            }
        }
    }

    if let Some(ref fd) = ls.shm_fd
        && !ls.shm_ptr.is_null()
        && ls.shm_len == byte_len
    {
        unsafe {
            std::ptr::copy_nonoverlapping(frame.as_ptr(), ls.shm_ptr as *mut u8, byte_len);
        }
        let pool = shm.create_pool(fd.as_fd(), byte_len as i32, qh, ());
        let buffer = pool.create_buffer(0, bw, bh, bw * 4, wl_shm::Format::Argb8888, qh, ());
        ls.surface.attach(Some(&buffer), 0, 0);
        ls.surface.damage_buffer(0, 0, bw, bh);
        ls.surface.commit();
        buffer.destroy();
        pool.destroy();
    }
    ls.scratch = frame;
}

impl SessionLockState {
    fn auth_visible(&self) -> bool {
        !self.password.is_empty() || self.checking || self.is_error
    }

    fn has_active_animation(&self) -> bool {
        let ui_target = if self.unlocking_at.is_some() { 0.0 } else { 1.0 };
        if (self.ui_t - ui_target).abs() > 0.01 {
            return true;
        }
        let target = if self.auth_visible() && self.unlocking_at.is_none() { 1.0 } else { 0.0 };
        let scale_target = if self.auth_visible() && self.unlocking_at.is_none() { 1.0 } else { 0.86 };
        let has_err = self.is_error && !self.error_text.is_empty();
        let h_target = if has_err { 158.0 } else { 130.0 };
        let morph_target = if self.checking { 1.0 } else { 0.0 };
        let err_target = if has_err { 1.0 } else { 0.0 };
        let confirm_target = if self.pending_power.is_some() { 1.0 } else { 0.0 };
        if (self.blur_t - target).abs() > 0.01
            || (self.card_t - target).abs() > 0.01
            || (self.card_scale - scale_target).abs() > 0.004
            || self.card_scale_vel.abs() > 0.01
            || (self.card_h_anim - h_target).abs() > 0.3
            || (self.morph_t - morph_target).abs() > 0.01
            || (self.err_text_t - err_target).abs() > 0.01
            || (self.confirm_t - confirm_target).abs() > 0.01
            || self.confirm_vel.abs() > 0.01
        {
            return true;
        }
        if self.shake_start.is_some_and(|t| t.elapsed().as_millis() < 380) {
            return true;
        }
        if self.dots.iter().any(|d| d.born_at.elapsed().as_millis() < 360) {
            return true;
        }
        if self.fp_active && !self.fp_is_error {
            return true;
        }
        if self.fp_shake_start.is_some_and(|t| t.elapsed().as_millis() < 440) {
            return true;
        }
        if self.pending_power.is_some() {
            return true;
        }
        false
    }

    fn step_animations(&mut self) {
        let dt = self.last_frame.elapsed().as_secs_f32().min(0.033);
        self.last_frame = Instant::now();

        if let Some(t0) = self.unlocking_at {
            let p = (t0.elapsed().as_secs_f32() / 0.24).clamp(0.0, 1.0);
            self.ui_t = 1.0 - p * p * p; // smooth cubic ease-out
            self.dirty = true;
            if p >= 1.0 {
                self.ui_t = 0.0;
                self.unlocked = true;
                return;
            }
        } else if self.fade_in_started {
            let p = (self.opened_at.elapsed().as_secs_f32() / 0.36).clamp(0.0, 1.0);
            let next_ui = 1.0 - (1.0 - p).powi(3);
            if (next_ui - self.ui_t).abs() > 0.002 || p < 1.0 {
                self.ui_t = next_ui;
                self.dirty = true;
            }
        }

        let target = if self.auth_visible() && self.unlocking_at.is_none() { 1.0 } else { 0.0 };
        let scale_target = if self.auth_visible() && self.unlocking_at.is_none() { 1.0 } else { 0.86 };
        let confirm_target = if self.pending_power.is_some() { 1.0 } else { 0.0 };

        // Smooth blur & card alpha
        let k = (dt * 12.0).min(1.0);
        let next_blur = self.blur_t + (target - self.blur_t) * k;
        let next_card = self.card_t + (target - self.card_t) * k;
        if (next_blur - self.blur_t).abs() > 0.002 || (next_card - self.card_t).abs() > 0.002 {
            self.blur_t = if (next_blur - target).abs() < 0.008 {
                target
            } else {
                next_blur
            };
            self.card_t = if (next_card - target).abs() < 0.008 {
                target
            } else {
                next_card
            };
            self.dirty = true;
        }

        // Smooth card height, input/button radius morph, and error text fade
        let has_err = self.is_error && !self.error_text.is_empty();
        let h_target = if has_err { 158.0 } else { 130.0 };
        let next_h = self.card_h_anim + (h_target - self.card_h_anim) * (dt * 14.0).min(1.0);
        if (next_h - self.card_h_anim).abs() > 0.05 {
            self.card_h_anim = if (next_h - h_target).abs() < 0.2 {
                h_target
            } else {
                next_h
            };
            self.dirty = true;
        }

        let morph_target = if self.checking { 1.0 } else { 0.0 };
        let next_m = self.morph_t + (morph_target - self.morph_t) * (dt * 14.0).min(1.0);
        if (next_m - self.morph_t).abs() > 0.002 {
            self.morph_t = if (next_m - morph_target).abs() < 0.008 {
                morph_target
            } else {
                next_m
            };
            self.dirty = true;
        }

        let err_target = if has_err { 1.0 } else { 0.0 };
        let next_e = self.err_text_t + (err_target - self.err_text_t) * (dt * 12.0).min(1.0);
        if (next_e - self.err_text_t).abs() > 0.002 {
            self.err_text_t = if (next_e - err_target).abs() < 0.008 {
                err_target
            } else {
                next_e
            };
            self.dirty = true;
        }

        // Underdamped spring physics for unlock card scale (expressive overshoot!)
        let card_force = (scale_target - self.card_scale) * 280.0 - self.card_scale_vel * 20.0;
        self.card_scale_vel += card_force * dt;
        self.card_scale += self.card_scale_vel * dt;
        if (self.card_scale - scale_target).abs() > 0.002 || self.card_scale_vel.abs() > 0.01 {
            self.dirty = true;
        } else {
            self.card_scale = scale_target;
            self.card_scale_vel = 0.0;
        }

        // Underdamped spring for power confirmation popup
        let c_force = (confirm_target - self.confirm_t) * 320.0 - self.confirm_vel * 24.0;
        self.confirm_vel += c_force * dt;
        self.confirm_t = (self.confirm_t + self.confirm_vel * dt).clamp(0.0, 1.15);
        if (self.confirm_t - confirm_target).abs() > 0.004 || self.confirm_vel.abs() > 0.01 {
            self.dirty = true;
        } else {
            self.confirm_t = confirm_target;
            self.confirm_vel = 0.0;
            if self.pending_power.is_none() {
                self.shown_power = None;
            }
        }

        if let Some(t0) = self.shake_start {
            if t0.elapsed().as_millis() < 380 {
                self.dirty = true;
            } else {
                self.shake_start = None;
                self.dirty = true;
            }
        }
        if self.dots.iter().any(|d| d.born_at.elapsed().as_millis() < 380) {
            self.dirty = true;
        }
        if let Some(t0) = self.fp_shake_start {
            if t0.elapsed().as_millis() < 440 {
                self.dirty = true;
            } else {
                self.fp_shake_start = None;
                self.dirty = true;
            }
        }
        if self.fp_active && !self.fp_is_error {
            self.dirty = true;
        }
        if let Some((_, at)) = self.pending_power
            && at.elapsed() > Duration::from_secs(5)
        {
            self.pending_power = None;
            self.dirty = true;
        }
    }

    fn submit_password(&mut self) {
        if self.checking || self.password.is_empty() {
            return;
        }
        let pw = std::mem::take(&mut self.password);
        self.dots.clear();
        self.checking = true;
        self.error_text.clear();
        self.is_error = false;
        self.dirty = true;
        let tx = self.auth_tx.clone();
        let user = self.username.clone();
        let _ = std::thread::Builder::new()
            .name("lock-pam".into())
            .spawn(move || match verify_pam_password(&user, &pw) {
                Ok(true) => {
                    let _ = tx.send(AuthMsg::PamResult {
                        ok: true,
                        msg: String::new(),
                    });
                }
                Ok(false) => {
                    let _ = tx.send(AuthMsg::PamResult {
                        ok: false,
                        msg: "Incorrect password".to_string(),
                    });
                }
                Err(e) => {
                    let _ = tx.send(AuthMsg::PamResult { ok: false, msg: e });
                }
            });
    }

    fn handle_pointer_click(&mut self) {
        let bw = self.pointer_surface_w as i32;
        let bh = self.pointer_surface_h as i32;
        if bw == 0 || bh == 0 {
            return;
        }
        let mx = self.pointer_x as i32;
        let my = self.pointer_y as i32;

        // Check confirmation dialog buttons first
        if let Some((action, _)) = self.pending_power {
            let (_bub, cancel_r, ok_r) = confirm_popup_rects(bw, bh, action);
            if hit_rect(mx, my, cancel_r) {
                self.pending_power = None;
                self.dirty = true;
                return;
            }
            if hit_rect(mx, my, ok_r) {
                self.pending_power = None;
                action.run();
                self.dirty = true;
                return;
            }
        }

        // Check power pills
        for action in [
            PowerAction::Suspend,
            PowerAction::Reboot,
            PowerAction::Poweroff,
        ] {
            if hit_rect(mx, my, power_pill_rect(bw, bh, action.index())) {
                if self.pending_power.is_some_and(|(a, _)| a == action) {
                    self.pending_power = None;
                } else {
                    self.pending_power = Some((action, Instant::now()));
                    self.shown_power = Some(action);
                }
                self.dirty = true;
                return;
            }
        }

        // Clicking elsewhere clears confirmation
        if self.pending_power.take().is_some() {
            self.dirty = true;
        }
    }
}

struct LockApp {
    compositor: Option<WlCompositor>,
    state: SessionLockState,
}

impl LockApp {
    fn attach_lock_surface(&mut self, global_name: u32, output: WlOutput, qh: &QueueHandle<Self>) {
        if self
            .state
            .surfaces
            .iter()
            .any(|s| s.global_name == global_name)
        {
            return;
        }
        let (Some(comp), Some(lock)) = (self.compositor.as_ref(), self.state.lock.as_ref()) else {
            return;
        };
        let surface = comp.create_surface(qh, ());
        let lock_surface = lock.get_lock_surface(&surface, &output, qh, global_name);
        self.state.surfaces.push(LockSurface {
            global_name,
            output,
            surface,
            lock_surface,
            width: 0,
            height: 0,
            configured: false,
            bg_clear: Vec::new(),
            bg_blur: Vec::new(),
            bg_size: (0, 0),
            snap_bg: None,
            scratch: Vec::new(),
            shm_fd: None,
            shm_ptr: std::ptr::null_mut(),
            shm_len: 0,
        });
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for LockApp {
    fn event(
        app: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            wl_registry::Event::Global {
                name,
                interface,
                version,
            } => match interface.as_str() {
                "ext_session_lock_manager_v1" => {
                    app.state.manager = Some(registry.bind::<ExtSessionLockManagerV1, _, _>(
                        name,
                        version.min(1),
                        qh,
                        (),
                    ));
                }
                "wl_compositor" => {
                    app.compositor =
                        Some(registry.bind::<WlCompositor, _, _>(name, version.min(5), qh, ()));
                }
                "wl_shm" => {
                    app.state.shm = Some(registry.bind::<WlShm, _, _>(name, version.min(1), qh, ()));
                }
                "wl_seat" if app.state.seat.is_none() => {
                    app.state.seat =
                        Some(registry.bind::<WlSeat, _, _>(name, version.min(7), qh, ()));
                }
                "wl_output" => {
                    let output = registry.bind::<WlOutput, _, _>(name, version.min(4), qh, ());
                    app.state.outputs.push((name, output.clone()));
                    if app.state.lock.is_some() {
                        app.attach_lock_surface(name, output, qh);
                    }
                }
                _ => {}
            },
            wl_registry::Event::GlobalRemove { name } => {
                app.state.outputs.retain(|(n, _)| *n != name);
                if let Some(pos) = app.state.surfaces.iter().position(|s| s.global_name == name) {
                    let ls = app.state.surfaces.remove(pos);
                    ls.lock_surface.destroy();
                    ls.surface.destroy();
                    ls.output.release();
                }
            }
            _ => {}
        }
    }
}

macro_rules! noop_dispatch {
    ($ty:ty) => {
        impl Dispatch<$ty, ()> for LockApp {
            fn event(
                _: &mut Self,
                _: &$ty,
                _: <$ty as wayland_client::Proxy>::Event,
                _: &(),
                _: &Connection,
                _: &QueueHandle<Self>,
            ) {
            }
        }
    };
}

noop_dispatch!(WlCompositor);
noop_dispatch!(WlShm);
noop_dispatch!(WlShmPool);
noop_dispatch!(WlBuffer);
noop_dispatch!(WlSurface);
noop_dispatch!(WlOutput);
noop_dispatch!(ExtSessionLockManagerV1);

impl Dispatch<WlSeat, ()> for LockApp {
    fn event(
        app: &mut Self,
        seat: &WlSeat,
        event: wl_seat::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_seat::Event::Capabilities { capabilities } = event
            && let WEnum::Value(caps) = capabilities
        {
            if caps.contains(wl_seat::Capability::Keyboard) && app.state.keyboard.is_none() {
                app.state.keyboard = Some(seat.get_keyboard(qh, ()));
            }
            if caps.contains(wl_seat::Capability::Pointer) && app.state.pointer.is_none() {
                app.state.pointer = Some(seat.get_pointer(qh, ()));
            }
        }
    }
}

impl Dispatch<WlPointer, ()> for LockApp {
    fn event(
        app: &mut Self,
        _: &WlPointer,
        event: wl_pointer::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            wl_pointer::Event::Enter {
                surface,
                surface_x,
                surface_y,
                ..
            } => {
                app.state.pointer_x = surface_x;
                app.state.pointer_y = surface_y;
                if let Some(ls) = app.state.surfaces.iter().find(|s| s.surface == surface) {
                    app.state.pointer_surface_w = ls.width;
                    app.state.pointer_surface_h = ls.height;
                }
            }
            wl_pointer::Event::Motion {
                surface_x,
                surface_y,
                ..
            } => {
                app.state.pointer_x = surface_x;
                app.state.pointer_y = surface_y;
                if surface_y > app.state.pointer_surface_h.saturating_sub(220) as f64
                    && surface_x > app.state.pointer_surface_w.saturating_sub(360) as f64
                {
                    app.state.dirty = true;
                }
            }
            wl_pointer::Event::Button {
                button, state, ..
            } => {
                if button == 0x110 && matches!(state, WEnum::Value(wl_pointer::ButtonState::Pressed))
                {
                    app.state.handle_pointer_click();
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<WlKeyboard, ()> for LockApp {
    fn event(
        app: &mut Self,
        _: &WlKeyboard,
        event: wl_keyboard::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            wl_keyboard::Event::Keymap { format, fd, size } => {
                if let WEnum::Value(wl_keyboard::KeymapFormat::XkbV1) = format {
                    let map = unsafe {
                        xkb::Keymap::new_from_fd(
                            &app.state.xkb_ctx,
                            fd,
                            size as usize,
                            xkb::KEYMAP_FORMAT_TEXT_V1,
                            xkb::KEYMAP_COMPILE_NO_FLAGS,
                        )
                    };
                    if let Ok(Some(km)) = map {
                        app.state.xkb_state = Some(xkb::State::new(&km));
                        app.state.xkb_keymap = Some(km);
                    }
                }
            }
            wl_keyboard::Event::Modifiers {
                mods_depressed,
                mods_latched,
                mods_locked,
                group,
                ..
            } => {
                if let Some(ref mut xs) = app.state.xkb_state {
                    xs.update_mask(mods_depressed, mods_latched, mods_locked, 0, 0, group);
                }
            }
            wl_keyboard::Event::Key { key, state, .. } => {
                if !matches!(state, WEnum::Value(wl_keyboard::KeyState::Pressed)) {
                    return;
                }
                if app.state.checking {
                    return;
                }
                let Some(ref xs) = app.state.xkb_state else {
                    return;
                };
                let kc = xkb::Keycode::new(key + 8);
                let sym = xs.key_get_one_sym(kc);
                match sym {
                    xkb::Keysym::Return | xkb::Keysym::KP_Enter => {
                        app.state.submit_password();
                    }
                    xkb::Keysym::BackSpace => {
                        app.state.password.pop();
                        app.state.dots.pop();
                        app.state.is_error = false;
                        app.state.dirty = true;
                    }
                    xkb::Keysym::Escape => {
                        app.state.password.clear();
                        app.state.dots.clear();
                        app.state.error_text.clear();
                        app.state.is_error = false;
                        app.state.pending_power = None;
                        app.state.dirty = true;
                    }
                    _ => {
                        let utf8 = xs.key_get_utf8(kc);
                        if !utf8.is_empty() && !utf8.chars().any(|c| c.is_control()) {
                            app.state.password.push_str(&utf8);
                            for _ in utf8.chars() {
                                let kind = app.state.shape_counter % 5;
                                app.state.shape_counter = app.state.shape_counter.wrapping_add(1);
                                app.state.dots.push(DotEntry {
                                    shape_kind: kind,
                                    born_at: Instant::now(),
                                });
                            }
                            app.state.is_error = false;
                            app.state.error_text.clear();
                            app.state.dirty = true;
                        }
                    }
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtSessionLockV1, ()> for LockApp {
    fn event(
        app: &mut Self,
        _: &ExtSessionLockV1,
        event: ext_session_lock_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            ext_session_lock_v1::Event::Locked => {
                app.state.locked = true;
                info!("session_lock: compositor confirmed ext-session-lock-v1 lock");
            }
            ext_session_lock_v1::Event::Finished => {
                app.state.failed = true;
                warn!("session_lock: compositor finished/refused lock");
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtSessionLockSurfaceV1, u32> for LockApp {
    fn event(
        app: &mut Self,
        lock_surface: &ExtSessionLockSurfaceV1,
        event: ext_session_lock_surface_v1::Event,
        global_name: &u32,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let ext_session_lock_surface_v1::Event::Configure {
            serial,
            width,
            height,
        } = event
        {
            lock_surface.ack_configure(serial);
            if let Some(ls) = app
                .state
                .surfaces
                .iter_mut()
                .find(|s| s.global_name == *global_name)
            {
                if width > 0 && height > 0 {
                    ls.width = width;
                    ls.height = height;
                    ls.configured = true;
                    app.state.dirty = true;
                }
            }
        }
    }
}

fn spawn_fprintd(
    tx: Sender<AuthMsg>,
    stop: Arc<AtomicBool>,
    child_slot: Arc<std::sync::Mutex<Option<Child>>>,
) {
    let _ = std::thread::Builder::new()
        .name("lock-fprintd".into())
        .spawn(move || {
            let mut first = true;
            while !stop.load(Ordering::Relaxed) {
                let mut child = match Command::new("fprintd-verify")
                    .stdout(Stdio::piped())
                    .stderr(Stdio::null())
                    .spawn()
                {
                    Ok(c) => c,
                    Err(_) => {
                        if first {
                            let _ = tx.send(AuthMsg::FingerprintStatus {
                                active: false,
                                is_error: false,
                            });
                        }
                        break;
                    }
                };
                first = false;
                let Some(stdout) = child.stdout.take() else {
                    let _ = child.kill();
                    let _ = child.wait();
                    break;
                };
                if let Ok(mut g) = child_slot.lock() {
                    *g = Some(child);
                }

                let mut matched = false;
                let mut saw_error = false;
                let reader = BufReader::new(stdout);
                for line in reader.lines().map_while(Result::ok) {
                    if stop.load(Ordering::Relaxed) {
                        break;
                    }
                    let low = line.to_ascii_lowercase();
                    if low.contains("verify-match") {
                        matched = true;
                        let _ = tx.send(AuthMsg::FingerprintMatch);
                        break;
                    } else if low.contains("verify-no-match")
                        || low.contains("verify-swipe-too-short")
                        || low.contains("verify-remove-and-retry")
                        || low.contains("verify-finger-not-centered")
                        || low.contains("verify-retry-scan")
                    {
                        saw_error = true;
                        let _ = tx.send(AuthMsg::FingerprintStatus {
                            active: true,
                            is_error: true,
                        });
                    } else if low.contains("place your") || low.contains("swipe") {
                        if !saw_error {
                            let _ = tx.send(AuthMsg::FingerprintStatus {
                                active: true,
                                is_error: false,
                            });
                        }
                    }
                }

                if let Ok(mut g) = child_slot.lock()
                    && let Some(mut c) = g.take()
                {
                    let _ = c.kill();
                    let _ = c.wait();
                }

                if matched || stop.load(Ordering::Relaxed) {
                    break;
                }

                // Brief pause so the user sees the failure hint before restarting fprintd-verify.
                let pause_ms = if saw_error { 900 } else { 500 };
                for _ in 0..(pause_ms / 50) {
                    if stop.load(Ordering::Relaxed) {
                        return;
                    }
                    std::thread::sleep(Duration::from_millis(50));
                }
                if !stop.load(Ordering::Relaxed) {
                    let _ = tx.send(AuthMsg::FingerprintStatus {
                        active: true,
                        is_error: false,
                    });
                }
            }
        });
}

/// Returns `true` if `ext-session-lock-v1` ran (locked & unlocked cleanly),
/// or `false` if the compositor does not support the protocol (caller should fall back).
pub fn run_ext_session_lock() -> bool {
    let conn = match Connection::connect_to_env() {
        Ok(c) => c,
        Err(err) => {
            warn!("session_lock: Wayland connect failed: {err}");
            return false;
        }
    };
    let mut eq = conn.new_event_queue::<LockApp>();
    let qh = eq.handle();
    let _registry = conn.display().get_registry(&qh, ());

    let cfg = ShellConfig::load_or_default();
    let pal = Palette::load(cfg.appearance.dark_mode);
    let (auth_tx, auth_rx) = mpsc::channel();
    let (battery_pct, battery_charging) = read_battery_info();

    // Load fonts (cached after first lock) and capture desktop snapshot in parallel.
    let (font_res, snap_res) = std::thread::scope(|s| {
        let f_handle = s.spawn(|| cached_fonts(&cfg.appearance.font_sans, &cfg.appearance.font_mono));
        let s_handle = s.spawn(|| crate::screencopy::capture_screen_bgra().ok());
        (
            f_handle.join().unwrap_or((None, None, None, None)),
            s_handle.join().unwrap_or(None),
        )
    });
    let (font_bold, font_medium, font_regular, font_mono) = font_res;

    let fp_stop = Arc::new(AtomicBool::new(false));
    let fp_child: Arc<std::sync::Mutex<Option<Child>>> = Arc::new(std::sync::Mutex::new(None));
    spawn_fprintd(auth_tx.clone(), Arc::clone(&fp_stop), Arc::clone(&fp_child));

    let mut app = LockApp {
        compositor: None,
        state: SessionLockState {
            manager: None,
            shm: None,
            seat: None,
            keyboard: None,
            pointer: None,
            lock: None,
            outputs: Vec::new(),
            surfaces: Vec::new(),
            locked: false,
            unlocked: false,
            unlocking_at: None,
            failed: false,
            opened_at: Instant::now(),
            fade_in_started: false,
            ui_t: 0.0,
            xkb_ctx: xkb::Context::new(xkb::CONTEXT_NO_FLAGS),
            xkb_keymap: None,
            xkb_state: None,
            pointer_x: 0.0,
            pointer_y: 0.0,
            pointer_surface_w: 0,
            pointer_surface_h: 0,
            pending_power: None,
            shown_power: None,
            confirm_t: 0.0,
            confirm_vel: 0.0,
            username: current_username(),
            password: String::new(),
            dots: Vec::new(),
            shape_counter: 0,
            checking: false,
            error_text: String::new(),
            is_error: false,
            fp_active: true,
            fp_is_error: false,
            fp_shake_start: None,
            blur_t: 0.0,
            card_t: 0.0,
            card_scale: 0.86,
            card_scale_vel: 0.0,
            card_h_anim: 130.0,
            morph_t: 0.0,
            err_text_t: 0.0,
            shake_start: None,
            last_frame: Instant::now(),
            dirty: true,
            use_24h: cfg.appearance.use_24h_clock,
            pal: LockPalette::from_palette(&pal),
            font_bold,
            font_medium,
            font_regular,
            font_mono,
            wallpaper_path: cfg.wallpaper.current,
            desktop_snap: None,
            battery_pct,
            battery_charging,
            auth_tx,
            auth_rx,
        },
    };

    if eq.roundtrip(&mut app).is_err() {
        fp_stop.store(true, Ordering::Relaxed);
        if let Ok(mut g) = fp_child.lock()
            && let Some(mut c) = g.take()
        {
            let _ = c.kill();
            let _ = c.wait();
        }
        return false;
    }
    let (Some(manager), Some(_shm), Some(_comp)) = (
        app.state.manager.clone(),
        app.state.shm.clone(),
        app.compositor.clone(),
    ) else {
        warn!("session_lock: compositor lacks ext_session_lock_manager_v1");
        fp_stop.store(true, Ordering::Relaxed);
        if let Ok(mut g) = fp_child.lock()
            && let Some(mut c) = g.take()
        {
            let _ = c.kill();
            let _ = c.wait();
        }
        return false;
    };

    // Use the snapshot captured in parallel right above for an instant lock-in crossfade.
    app.state.desktop_snap = snap_res;
    app.state.opened_at = Instant::now();
    app.state.last_frame = Instant::now();

    let lock = manager.lock(&qh, ());
    app.state.lock = Some(lock);

    let initial_outputs = app.state.outputs.clone();
    for (name, output) in initial_outputs {
        app.attach_lock_surface(name, output, &qh);
    }

    let mut last_minute = Local::now().format("%M").to_string();

    while !app.state.unlocked && !app.state.failed {
        while let Ok(msg) = app.state.auth_rx.try_recv() {
            match msg {
                AuthMsg::PamResult { ok, msg } => {
                    app.state.checking = false;
                    if ok {
                        if app.state.unlocking_at.is_none() {
                            app.state.unlocking_at = Some(Instant::now());
                        }
                        app.state.pending_power = None;
                        app.state.dirty = true;
                    } else {
                        app.state.error_text = msg;
                        app.state.is_error = true;
                        app.state.shake_start = Some(Instant::now());
                        app.state.dirty = true;
                    }
                }
                AuthMsg::FingerprintMatch => {
                    if app.state.unlocking_at.is_none() {
                        app.state.unlocking_at = Some(Instant::now());
                    }
                    app.state.pending_power = None;
                    app.state.dirty = true;
                }
                AuthMsg::FingerprintStatus {
                    active,
                    is_error,
                    ..
                } => {
                    app.state.fp_active = active;
                    app.state.fp_is_error = is_error;
                    if is_error {
                        app.state.fp_shake_start = Some(Instant::now());
                    }
                    app.state.dirty = true;
                }
            }
        }
        if app.state.unlocked {
            break;
        }

        let cur_min = Local::now().format("%M").to_string();
        if cur_min != last_minute {
            last_minute = cur_min;
            let (pct, chg) = read_battery_info();
            app.state.battery_pct = pct;
            app.state.battery_charging = chg;
            app.state.dirty = true;
        }

        app.state.step_animations();
        if app.state.unlocked {
            break;
        }
        if app.state.unlocking_at.is_none()
            && app.state.ui_t >= 0.99
            && let Some((_, _, mut raw)) = app.state.desktop_snap.take()
        {
            raw.fill(0);
        }

        if app.state.dirty
            && let Some(shm) = app.state.shm.clone()
        {
            app.state.dirty = false;
            let surfaces = std::mem::take(&mut app.state.surfaces);
            let mut out_surfaces = Vec::with_capacity(surfaces.len());
            for mut ls in surfaces {
                if ls.configured {
                    render_lock_surface(&mut ls, &shm, &qh, &app.state);
                    if !app.state.fade_in_started {
                        app.state.fade_in_started = true;
                        app.state.opened_at = Instant::now();
                        app.state.last_frame = Instant::now();
                        app.state.dirty = true;
                    }
                }
                out_surfaces.push(ls);
            }
            app.state.surfaces = out_surfaces;
        }

        let _ = eq.flush();
        let wl_fd = conn.as_fd().as_raw_fd();
        let mut pfd = libc::pollfd {
            fd: wl_fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let timeout_ms = if app.state.has_active_animation() {
            16
        } else {
            250
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
        if rc < 0 {
            let err = std::io::Error::last_os_error();
            if err.kind() != std::io::ErrorKind::Interrupted {
                warn!("session_lock: wayland poll error: {err}");
                app.state.failed = true;
            }
        } else if rc > 0 {
            if (pfd.revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL)) != 0 {
                warn!("session_lock: wayland connection closed/errored (revents={})", pfd.revents);
                app.state.failed = true;
            } else if (pfd.revents & libc::POLLIN) != 0 {
                if let Some(guard) = eq.prepare_read() {
                    if let Err(err) = guard.read() {
                        let is_would_block = matches!(
                            &err,
                            wayland_client::backend::WaylandError::Io(io_err)
                                if io_err.kind() == std::io::ErrorKind::WouldBlock
                        );
                        if !is_would_block {
                            warn!("session_lock: wayland read failed: {err}");
                            app.state.failed = true;
                        }
                    }
                }
                if !app.state.failed
                    && let Err(err) = eq.dispatch_pending(&mut app)
                {
                    warn!("session_lock: wayland dispatch failed: {err}");
                    app.state.failed = true;
                }
            }
        }
    }

    // Best-effort zeroing of in-memory password buffer on exit.
    unsafe {
        app.state.password.as_bytes_mut().fill(0);
    }
    app.state.password.clear();

    fp_stop.store(true, Ordering::Relaxed);
    if let Ok(mut g) = fp_child.lock()
        && let Some(mut child) = g.take()
    {
        let _ = child.kill();
        let _ = child.wait();
    }

    if app.state.unlocked
        && let Some(lock) = app.state.lock.take()
    {
        lock.unlock_and_destroy();
        let _ = eq.roundtrip(&mut app);
        info!("session_lock: unlocked cleanly");
        return true;
    }

    if let Some(lock) = app.state.lock.take() {
        lock.destroy();
        let _ = eq.flush();
    }

    false
}
