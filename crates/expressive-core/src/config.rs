use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;

/// Clean typed configuration for expd (`~/.config/expd/config.toml`).
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct ShellConfig {
    pub appearance: AppearanceConfig,
    pub motion: MotionConfig,
    pub media: MediaConfig,
    pub dock: DockConfig,
    pub bar: BarConfig,
    pub wallpaper: WallpaperConfig,
    pub launcher: LauncherConfig,
    pub night_light: NightLightConfig,
    pub screenshots: ScreenshotsConfig,
    pub power: PowerConfig,
    pub desktop: DesktopConfig,
    pub plugins: PluginsConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct DesktopWidgetItem {
    pub uid: String,
    #[serde(rename = "type")]
    pub widget_type: String,
    pub x: i32,
    pub y: i32,
}

impl Default for DesktopWidgetItem {
    fn default() -> Self {
        Self {
            uid: "w-clock".to_string(),
            widget_type: "clock".to_string(),
            x: 24,
            y: 52,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct DesktopConfig {
    pub widgets_visible: bool,
    pub widgets: Vec<DesktopWidgetItem>,
}

impl Default for DesktopConfig {
    fn default() -> Self {
        Self {
            widgets_visible: true,
            widgets: Vec::new(),
        }
    }
}

pub const ALL_TOP_BAR_ITEMS: &[&str] = &[
    "clock",
    "pss",
    "workspaces",
    "media",
    "tray",
    "keyboard",
    "notifications",
    "status",
];

fn is_valid_plugin_ident(s: &str) -> bool {
    let mut chars = s.chars();
    match chars.next() {
        Some(c) if c.is_ascii_lowercase() || c.is_ascii_digit() => {}
        _ => return false,
    }
    chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_')
}

/// Returns true if `id` matches `"plugin:<pluginId>:<slotId>"`.
pub fn is_plugin_bar_item(id: &str) -> bool {
    let Some(rest) = id.strip_prefix("plugin:") else {
        return false;
    };
    let Some((pid, sid)) = rest.split_once(':') else {
        return false;
    };
    !sid.contains(':') && is_valid_plugin_ident(pid) && is_valid_plugin_ident(sid)
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct PluginsConfig {
    pub enabled: Vec<String>,
    pub settings: HashMap<String, HashMap<String, toml::Value>>,
    pub instances: HashMap<String, HashMap<String, toml::Value>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct PillOverride {
    /// `""` (inherit), `"none"`, `"filled"`, or `"border"`
    pub surface: String,
    /// `-1` (inherit global `pill_border_width`), `0..=6`
    pub border_width: i32,
    /// `""` (default), `"surface"`, `"primary"`, `"primaryContainer"`,
    /// `"secondary"`, `"secondaryContainer"`, `"tertiary"`
    pub bg_tone: String,
}

impl Default for PillOverride {
    fn default() -> Self {
        Self {
            surface: String::new(),
            border_width: -1,
            bg_tone: String::new(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct BarConfig {
    pub top_bar_items: Vec<String>,
    pub top_bar_left: Vec<String>,
    pub top_bar_center: Vec<String>,
    pub top_bar_right: Vec<String>,
    pub qs_tiles: Vec<String>,
    pub qs_tile_spans: HashMap<String, u8>,
    // Geometry & surface
    pub height: u32,
    pub edge_margin: u32,
    pub section_spacing: u32,
    /// `"top"` or `"bottom"`
    pub position: String,
    /// `"gradient"`, `"solid"`, `"floating"`, or `"transparent"`
    pub bg_style: String,
    pub bg_opacity: f64,
    pub pill_opacity: f64,
    /// `-1` uses Theme.radiusPill; `0..=24` sets explicit pixel radius
    pub pill_radius: i32,
    pub pill_border_width: u32,
    /// `"default"` (workspaces/media only), `"filled"` (all pills), or `"border"` (border only on all pills)
    pub pill_surface_mode: String,
    pub pill_overrides: HashMap<String, PillOverride>,
    // Clock & Date
    pub clock_show_seconds: bool,
    pub clock_show_date: bool,
    /// `"short"`, `"numeric"`, `"iso"`, `"weekday"`, or `"custom"`
    pub clock_date_format: String,
    pub clock_strftime: String,
    // Workspaces
    pub ws_hide_empty: bool,
    pub ws_show_scratchpads: bool,
    pub ws_scroll_switch: bool,
    // Media pill
    pub media_always_show: bool,
    pub media_show_artist: bool,
    pub media_max_width: u32,
    pub media_show_play_controls: bool,
    pub media_dynamic_color: bool,
    // Status cluster
    pub status_show_audio: bool,
    pub status_show_network: bool,
    pub status_show_bluetooth: bool,
    pub status_show_battery: bool,
    pub status_show_battery_pct: bool,
    pub status_show_volume_pct: bool,
    // Notifications, tray, keyboard
    pub notif_hide_when_empty: bool,
    pub notif_show_badge: bool,
    pub tray_icon_size: u32,
    pub kb_always_show: bool,
}

impl BarConfig {
    /// Ensures every known top bar item appears at most once across left/center/right
    /// and strips unknown ids. Missing items remain hidden until re-added by the user.
    pub fn normalize_top_bar_sections(&mut self) {
        let mut seen = std::collections::HashSet::new();
        let filter_section = |items: &mut Vec<String>, seen: &mut std::collections::HashSet<String>| {
            items.retain(|id| {
                (ALL_TOP_BAR_ITEMS.contains(&id.as_str()) || is_plugin_bar_item(id))
                    && seen.insert(id.clone())
            });
        };
        filter_section(&mut self.top_bar_left, &mut seen);
        filter_section(&mut self.top_bar_center, &mut seen);
        filter_section(&mut self.top_bar_right, &mut seen);
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct NightLightConfig {
    pub enabled: bool,
    pub temperature_k: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct ScreenshotsConfig {
    pub dir: String,
    pub format: String,
    pub copy_to_clipboard: bool,
    pub instant_on_release: bool,
    pub window_snap: bool,
    pub delay_sec: u32,
    /// `"shift"` or `"ctrl"`
    pub move_key: String,
    /// `"hex"`, `"rgb"`, or `"hsl"`
    pub color_picker_format: String,
    pub recent_colors: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct PowerConfig {
    pub battery_warn_threshold: u32,
    pub idle_lock_sec: u32,
    pub idle_suspend_sec: u32,
    pub experimental_lock: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct DockConfig {
    /// `"popup"`, `"always"`, or `"off"`
    pub mode: String,
    /// `"none"`, `"name"`, or `"window"`
    pub tooltips: String,
    pub pinned_apps: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct WallpaperConfig {
    pub dir: String,
    pub current: String,
    pub use_awww: bool,
    pub auto_rotate: bool,
    pub rotate_interval_sec: u64,
    pub rotate_order: String,
    pub color_scheme: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct LauncherConfig {
    pub sort_by_usage: bool,
    pub launch_counts: HashMap<String, u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct AppearanceConfig {
    pub dark_mode: bool,
    pub use_24h_clock: bool,
    pub font_sans: String,
    pub font_mono: String,
    pub enabled_templates: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct MotionConfig {
    /// Damping ratio for M3E morph springs (< 1.0 gives expressive overshoot).
    pub morph_damping_ratio: f64,
    /// Stiffness for M3E morph springs.
    pub morph_stiffness: f64,
    /// Damping ratio for shade pop-in springs.
    pub pop_damping_ratio: f64,
    /// Stiffness for shade pop-in springs.
    pub pop_stiffness: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct MediaConfig {
    pub visualizer_enabled: bool,
}

impl Default for ShellConfig {
    fn default() -> Self {
        Self {
            appearance: AppearanceConfig::default(),
            motion: MotionConfig::default(),
            media: MediaConfig::default(),
            dock: DockConfig::default(),
            bar: BarConfig::default(),
            wallpaper: WallpaperConfig::default(),
            launcher: LauncherConfig::default(),
            night_light: NightLightConfig::default(),
            screenshots: ScreenshotsConfig::default(),
            power: PowerConfig::default(),
            desktop: DesktopConfig::default(),
            plugins: PluginsConfig::default(),
        }
    }
}

impl Default for BarConfig {
    fn default() -> Self {
        let qs_tiles = vec![
            "wifi".to_string(),
            "bluetooth".to_string(),
            "mic".to_string(),
            "theme".to_string(),
            "dnd".to_string(),
            "ppd".to_string(),
            "audio".to_string(),
            "visualizer".to_string(),
        ];
        let mut qs_tile_spans = HashMap::new();
        for id in &qs_tiles {
            qs_tile_spans.insert(id.clone(), 2);
        }
        Self {
            top_bar_items: vec![
                "media".to_string(),
                "tray".to_string(),
                "keyboard".to_string(),
                "notifications".to_string(),
                "status".to_string(),
            ],
            top_bar_left: vec!["clock".to_string()],
            top_bar_center: vec!["workspaces".to_string()],
            top_bar_right: vec![
                "media".to_string(),
                "tray".to_string(),
                "keyboard".to_string(),
                "notifications".to_string(),
                "status".to_string(),
            ],
            qs_tiles,
            qs_tile_spans,
            height: 34,
            edge_margin: 14,
            section_spacing: 8,
            position: "top".to_string(),
            bg_style: "gradient".to_string(),
            bg_opacity: 0.80,
            pill_opacity: 1.0,
            pill_radius: -1,
            pill_border_width: 1,
            pill_surface_mode: "default".to_string(),
            pill_overrides: HashMap::new(),
            clock_show_seconds: false,
            clock_show_date: true,
            clock_date_format: "short".to_string(),
            clock_strftime: String::new(),
            ws_hide_empty: false,
            ws_show_scratchpads: true,
            ws_scroll_switch: true,
            media_always_show: false,
            media_show_artist: false,
            media_max_width: 184,
            media_show_play_controls: true,
            media_dynamic_color: true,
            status_show_audio: true,
            status_show_network: true,
            status_show_bluetooth: true,
            status_show_battery: true,
            status_show_battery_pct: false,
            status_show_volume_pct: false,
            notif_hide_when_empty: false,
            notif_show_badge: true,
            tray_icon_size: 16,
            kb_always_show: false,
        }
    }
}

impl Default for NightLightConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            temperature_k: 4000,
        }
    }
}

impl Default for ScreenshotsConfig {
    fn default() -> Self {
        Self {
            dir: "~/Pictures/Screenshots".to_string(),
            format: "png".to_string(),
            copy_to_clipboard: true,
            instant_on_release: false,
            window_snap: true,
            delay_sec: 0,
            move_key: "shift".to_string(),
            color_picker_format: "hex".to_string(),
            recent_colors: Vec::new(),
        }
    }
}

impl Default for PowerConfig {
    fn default() -> Self {
        Self {
            battery_warn_threshold: 20,
            idle_lock_sec: 300,
            idle_suspend_sec: 900,
            experimental_lock: false,
        }
    }
}

impl Default for DockConfig {
    fn default() -> Self {
        Self {
            mode: "popup".to_string(),
            tooltips: "name".to_string(),
            pinned_apps: vec![
                "helium".to_string(),
                "dev.zed.Zed".to_string(),
                "md.obsidian.Obsidian".to_string(),
                "spotify".to_string(),
            ],
        }
    }
}

impl Default for WallpaperConfig {
    fn default() -> Self {
        Self {
            dir: "~/Pictures/Wallpapers".to_string(),
            current: String::new(),
            use_awww: true,
            auto_rotate: false,
            rotate_interval_sec: 300,
            rotate_order: "random".to_string(),
            color_scheme: "scheme-vibrant".to_string(),
        }
    }
}

impl Default for LauncherConfig {
    fn default() -> Self {
        Self {
            sort_by_usage: true,
            launch_counts: HashMap::new(),
        }
    }
}

impl Default for AppearanceConfig {
    fn default() -> Self {
        Self {
            dark_mode: true,
            use_24h_clock: false,
            font_sans: "Poppins".to_string(),
            font_mono: "JetBrainsMono Nerd Font".to_string(),
            enabled_templates: Vec::new(),
        }
    }
}

impl Default for MotionConfig {
    fn default() -> Self {
        Self {
            morph_damping_ratio: 0.72,
            morph_stiffness: 420.0,
            pop_damping_ratio: 0.68,
            pop_stiffness: 480.0,
        }
    }
}

impl Default for MediaConfig {
    fn default() -> Self {
        Self {
            visualizer_enabled: true,
        }
    }
}

impl ShellConfig {
    pub fn config_dir() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(|| PathBuf::from("."))
            .join("expd")
    }

    pub fn config_path() -> PathBuf {
        Self::config_dir().join("config.toml")
    }

    pub fn colors_path() -> PathBuf {
        Self::config_dir().join("colors.json")
    }

    pub fn load_or_default() -> Self {
        let path = Self::config_path();
        let mut cfg = match std::fs::read_to_string(&path) {
            Ok(raw) => match toml::from_str(&raw) {
                Ok(cfg) => cfg,
                Err(err) => {
                    tracing::warn!("Failed to parse {}: {err}; using defaults", path.display());
                    Self::default()
                }
            },
            Err(_) => {
                let mut cfg = Self::default();
                cfg.seed_from_legacy_settings();
                let _ = cfg.save();
                cfg
            }
        };
        // Also seed wallpaper/pins/frecency from v1 settings.json if still unset in v2 config
        if cfg.wallpaper.current.is_empty() && cfg.launcher.launch_counts.is_empty() {
            cfg.seed_from_legacy_settings();
        }
        cfg.bar.normalize_top_bar_sections();
        cfg
    }

    /// Read-only migration helper: imports pinned apps, wallpapers dir, and frecency from
    /// existing `~/.config/expd/settings.json` without ever modifying it.
    fn seed_from_legacy_settings(&mut self) {
        let legacy = Self::config_dir().join("settings.json");
        let Ok(raw) = std::fs::read_to_string(&legacy) else {
            return;
        };
        let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) else {
            return;
        };
        if let Some(wp_dir) = val.get("wallpapersDir").and_then(|v| v.as_str())
            && !wp_dir.is_empty()
        {
            self.wallpaper.dir = wp_dir.to_string();
        }
        if let Some(cur) = val.get("currentWallpaper").and_then(|v| v.as_str())
            && !cur.is_empty()
        {
            self.wallpaper.current = cur.to_string();
        }
        if let Some(awww) = val.get("useAwww").and_then(|v| v.as_bool()) {
            self.wallpaper.use_awww = awww;
        }
        if let Some(rot) = val.get("autoRotate").and_then(|v| v.as_bool()) {
            self.wallpaper.auto_rotate = rot;
        }
        if let Some(sec) = val.get("rotateIntervalSec").and_then(|v| v.as_u64()) {
            self.wallpaper.rotate_interval_sec = sec.max(30);
        }
        if let Some(pins) = val.get("pinnedApps").and_then(|v| v.as_array()) {
            let list: Vec<String> = pins
                .iter()
                .filter_map(|v| v.as_str().map(String::from))
                .collect();
            if !list.is_empty() {
                self.dock.pinned_apps = list;
            }
        }
        if let Some(counts) = val.get("appLaunchCounts").and_then(|v| v.as_object()) {
            for (k, v) in counts {
                if let Some(n) = v.as_u64() {
                    self.launcher.launch_counts.insert(k.clone(), n as u32);
                }
            }
        }
    }

    pub fn save(&self) -> anyhow::Result<()> {
        let dir = Self::config_dir();
        std::fs::create_dir_all(&dir)?;
        let content = toml::to_string_pretty(self)?;
        std::fs::write(Self::config_path(), content)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bar_config_defaults_when_upgrading_old_toml() {
        let old = r#"
[bar]
top_bar_items = ["media", "tray", "keyboard", "notifications", "status"]
"#;
        let mut cfg: ShellConfig = toml::from_str(old).expect("parse old config");
        cfg.bar.normalize_top_bar_sections();
        assert_eq!(cfg.bar.top_bar_left, vec!["clock"]);
        assert_eq!(cfg.bar.top_bar_center, vec!["workspaces"]);
        assert_eq!(
            cfg.bar.top_bar_right,
            vec!["media", "tray", "keyboard", "notifications", "status"]
        );
    }

    #[test]
    fn bar_config_preserves_removed_items_and_dedups() {
        let mut bar = BarConfig {
            top_bar_left: vec![],
            top_bar_center: vec!["workspaces".into(), "bogus".into()],
            top_bar_right: vec!["status".into(), "workspaces".into(), "status".into()],
            ..BarConfig::default()
        };
        bar.normalize_top_bar_sections();
        assert!(bar.top_bar_left.is_empty());
        assert_eq!(bar.top_bar_center, vec!["workspaces"]);
        assert_eq!(bar.top_bar_right, vec!["status"]);
    }

    #[test]
    fn bar_config_preserves_plugin_slot_refs() {
        let mut bar = BarConfig {
            top_bar_left: vec!["clock".into(), "plugin:weather:current".into()],
            top_bar_center: vec!["plugin:weather:bad:id".into()],
            top_bar_right: vec!["plugin:weather:current".into(), "plugin:foo-1:bar_2".into()],
            ..BarConfig::default()
        };
        bar.normalize_top_bar_sections();
        assert_eq!(bar.top_bar_left, vec!["clock", "plugin:weather:current"]);
        assert!(bar.top_bar_center.is_empty());
        assert_eq!(bar.top_bar_right, vec!["plugin:foo-1:bar_2"]);
    }
}
