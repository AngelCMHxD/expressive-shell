#![recursion_limit = "256"]

use expressive_core::audio::{self, AudioHandle};
use expressive_core::audio_viz::{self, AudioVizHandle};
use expressive_core::backlight::{self, BacklightHandle};
use expressive_core::bangs::{self, BangCatalog};
use expressive_core::bluetooth::{self, BluetoothHandle};
use expressive_core::calendar::{self, CalendarHandle};
use expressive_core::config::ShellConfig;
use expressive_core::desktop::{self, AppCatalog};
use expressive_core::logind;
use expressive_core::plugins::{self, PluginManager};
use expressive_core::mpris::{self, MediaCommand};
use expressive_core::network::{self, NetworkHandle};
use expressive_core::notifications::{self, NotificationEntry, NotificationEvent, NotificationHandle};
use expressive_core::power_profiles::{self, PowerProfileHandle};
use expressive_core::theme::{self, Palette};
use expressive_core::tray::{self, TrayHandle, TrayMenuEntry};
use expressive_core::umbriel::{self, UmbrielState};
use expressive_core::upower;
use expressive_core::wallpaper::WallpaperHandle;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::ffi::{CStr, c_char, c_int, c_void};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::mpsc;

pub type EsEventCallback = extern "C" fn(
    user_data: *mut c_void,
    topic_ptr: *const c_char,
    topic_len: usize,
    json_ptr: *const c_char,
    json_len: usize,
);

#[repr(C)]
pub struct EsImageOut {
    pub rgba_ptr: *mut u8,
    pub rgba_len: usize,
    pub width: i32,
    pub height: i32,
}

#[derive(Clone, Copy)]
struct CallbackSink {
    cb: EsEventCallback,
    user_data: usize,
}

// Safety: C++ host guarantees `EsEventCallback` is thread-safe (uses QMetaObject::invokeMethod).
unsafe impl Send for CallbackSink {}
unsafe impl Sync for CallbackSink {}

impl CallbackSink {
    fn emit(&self, topic: &str, value: &Value) {
        let json = value.to_string();
        (self.cb)(
            self.user_data as *mut c_void,
            topic.as_ptr() as *const c_char,
            topic.len(),
            json.as_ptr() as *const c_char,
            json.len(),
        );
    }
}

pub struct EsCore {
    rt: tokio::runtime::Runtime,
    sink: CallbackSink,
    cfg: Arc<Mutex<ShellConfig>>,
    dark_mode: Arc<AtomicBool>,
    viz_enabled: Arc<AtomicBool>,
    catalog: Arc<RwLock<Arc<AppCatalog>>>,
    bangs: Arc<BangCatalog>,
    audio: Arc<AudioHandle>,
    viz: Arc<AudioVizHandle>,
    backlight: Arc<BacklightHandle>,
    network: Arc<NetworkHandle>,
    bluetooth: Arc<BluetoothHandle>,
    power: Arc<PowerProfileHandle>,
    notifications: Arc<NotificationHandle>,
    calendar: Arc<CalendarHandle>,
    tray: Arc<TrayHandle>,
    wallpaper: Arc<WallpaperHandle>,
    sysmon: Arc<expressive_core::sysmon::SysMonHandle>,
    polkit: Arc<expressive_core::polkit::PolkitHandle>,
    clipboard: Arc<expressive_core::clipboard::ClipboardHandle>,
    emoji: Arc<expressive_core::emoji::EmojiHandle>,
    idle: Arc<expressive_core::idle::IdleHandle>,
    nightlight: Arc<expressive_core::nightlight::NightLightHandle>,
    plugins: Arc<PluginManager>,
    session_locking: Arc<AtomicBool>,
    lock: Arc<expressive_core::lock::LockHandle>,
    mpris_cmd_tx: mpsc::UnboundedSender<MediaCommand>,
    umbriel_rx: tokio::sync::watch::Receiver<UmbrielState>,
    last_cycled: Arc<Mutex<HashMap<String, String>>>,
}

fn ipc_socket_path() -> PathBuf {
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(runtime).join("expd.sock")
}

fn palette_json(p: &Palette) -> Value {
    json!({
        "darkMode": p.dark_mode,
        "primary": p.primary,
        "onPrimary": p.on_primary,
        "primaryContainer": p.primary_container,
        "onPrimaryContainer": p.on_primary_container,
        "secondary": p.secondary,
        "secondaryContainer": p.secondary_container,
        "onSecondaryContainer": p.on_secondary_container,
        "tertiary": p.tertiary,
        "surface": p.surface,
        "surfaceContainerLow": p.surface_container_low,
        "surfaceContainer": p.surface_container,
        "surfaceContainerHigh": p.surface_container_high,
        "surfaceContainerHighest": p.surface_container_highest,
        "onSurface": p.on_surface,
        "onSurfaceVariant": p.on_surface_variant,
        "outline": p.outline,
        "outlineVariant": p.outline_variant,
        "error": p.error,
    })
}

fn config_json(c: &ShellConfig) -> Value {
    json!({
        "darkMode": c.appearance.dark_mode,
        "fontSans": c.appearance.font_sans,
        "fontMono": c.appearance.font_mono,
        "use24hClock": c.appearance.use_24h_clock,
        "visualizerEnabled": c.media.visualizer_enabled,
        "dockMode": c.dock.mode,
        "dockTooltips": c.dock.tooltips,
        "pinnedApps": c.dock.pinned_apps,
        "topBarItems": c.bar.top_bar_items,
        "topBarLeft": c.bar.top_bar_left,
        "topBarCenter": c.bar.top_bar_center,
        "topBarRight": c.bar.top_bar_right,
        "qsTiles": c.bar.qs_tiles,
        "qsTileSpans": c.bar.qs_tile_spans,
        "barHeight": c.bar.height,
        "barEdgeMargin": c.bar.edge_margin,
        "barSectionSpacing": c.bar.section_spacing,
        "barPosition": c.bar.position,
        "barBgStyle": c.bar.bg_style,
        "barBgOpacity": c.bar.bg_opacity,
        "barPillOpacity": c.bar.pill_opacity,
        "barPillRadius": c.bar.pill_radius,
        "barPillBorderWidth": c.bar.pill_border_width,
        "barPillSurfaceMode": c.bar.pill_surface_mode,
        "barPillOverrides": c.bar.pill_overrides,
        "clockShowSeconds": c.bar.clock_show_seconds,
        "clockShowDate": c.bar.clock_show_date,
        "clockDateFormat": c.bar.clock_date_format,
        "clockStrftime": c.bar.clock_strftime,
        "wsHideEmpty": c.bar.ws_hide_empty,
        "wsShowScratchpads": c.bar.ws_show_scratchpads,
        "wsScrollSwitch": c.bar.ws_scroll_switch,
        "mediaAlwaysShow": c.bar.media_always_show,
        "mediaShowArtist": c.bar.media_show_artist,
        "mediaMaxWidth": c.bar.media_max_width,
        "mediaShowPlayControls": c.bar.media_show_play_controls,
        "mediaDynamicColor": c.bar.media_dynamic_color,
        "statusShowAudio": c.bar.status_show_audio,
        "statusShowNetwork": c.bar.status_show_network,
        "statusShowBluetooth": c.bar.status_show_bluetooth,
        "statusShowBattery": c.bar.status_show_battery,
        "statusShowBatteryPct": c.bar.status_show_battery_pct,
        "statusShowVolumePct": c.bar.status_show_volume_pct,
        "notifHideWhenEmpty": c.bar.notif_hide_when_empty,
        "notifShowBadge": c.bar.notif_show_badge,
        "trayIconSize": c.bar.tray_icon_size,
        "kbAlwaysShow": c.bar.kb_always_show,
        "sortByUsage": c.launcher.sort_by_usage,
        "launchCounts": c.launcher.launch_counts,
        "wallpaperDir": c.wallpaper.dir,
        "rotateIntervalSec": c.wallpaper.rotate_interval_sec,
        "rotateOrder": c.wallpaper.rotate_order,
        "colorScheme": c.wallpaper.color_scheme,
        "enabledTemplates": c.appearance.enabled_templates,
        "morphDampingRatio": c.motion.morph_damping_ratio,
        "morphStiffness": c.motion.morph_stiffness,
        "popDampingRatio": c.motion.pop_damping_ratio,
        "popStiffness": c.motion.pop_stiffness,
        "nightLightEnabled": c.night_light.enabled,
        "nightLightTemp": c.night_light.temperature_k,
        "screenshotDir": c.screenshots.dir,
        "screenshotFormat": c.screenshots.format,
        "screenshotCopyClipboard": c.screenshots.copy_to_clipboard,
        "screenshotInstant": c.screenshots.instant_on_release,
        "screenshotWindowSnap": c.screenshots.window_snap,
        "screenshotDelaySec": c.screenshots.delay_sec,
        "screenshotMoveKey": c.screenshots.move_key,
        "colorPickerFormat": c.screenshots.color_picker_format,
        "recentColors": c.screenshots.recent_colors,
        "desktopWidgetsVisible": c.desktop.widgets_visible,
        "desktopWidgets": c.desktop.widgets,
        "batteryWarnThreshold": c.power.battery_warn_threshold,
        "idleLockSec": c.power.idle_lock_sec,
        "idleSuspendSec": c.power.idle_suspend_sec,
        "experimentalLock": c.power.experimental_lock,
        "plugins": plugins::plugins_config_json(&c.plugins),
    })
}

fn has_bin(bin: &str) -> bool {
    let Some(path_var) = std::env::var_os("PATH") else {
        return false;
    };
    std::env::split_paths(&path_var).any(|dir| dir.join(bin).is_file())
}

fn deps_json(installing: &str) -> Value {
    expressive_core::deps::deps_json(installing, "", "")
}

fn umbriel_json(st: &UmbrielState) -> Value {
    let workspaces: Vec<Value> = st
        .workspaces
        .iter()
        .map(|ws| {
            let wins: Vec<Value> = st
                .windows_in_workspace(&ws.id)
                .into_iter()
                .map(|w| {
                    json!({
                        "id": w.id,
                        "appId": w.app_id,
                        "title": w.title,
                        "active": w.active,
                        "focused": w.focused,
                        "visible": w.visible,
                        "fullscreen": w.fullscreen,
                    })
                })
                .collect();
            json!({
                "id": ws.id,
                "index": ws.index,
                "name": ws.name,
                "output": ws.output,
                "active": ws.active,
                "focused": ws.focused,
                "occupied": ws.occupied || !wins.is_empty(),
                "urgent": ws.urgent,
                "windowCount": wins.len(),
                "windows": wins,
            })
        })
        .collect();

    let scratchpads: Vec<Value> = st
        .scratchpads()
        .into_iter()
        .map(|s| {
            json!({
                "name": s.name,
                "appId": s.app_id,
                "visible": s.visible,
            })
        })
        .collect();

    let windows: Vec<Value> = st
        .windows
        .iter()
        .map(|w| {
            json!({
                "id": w.id,
                "appId": w.app_id,
                "title": w.title,
                "output": w.output,
                "workspace": w.workspace,
                "active": w.active,
                "focused": w.focused,
                "visible": w.visible,
                "fullscreen": w.fullscreen,
                "floating": w.floating,
                "minimized": w.minimized,
                "tab_hidden": w.tab_hidden,
                "x": w.x,
                "y": w.y,
                "w": w.w,
                "h": w.h,
                "scratchpad": w.scratchpad,
            })
        })
        .collect();

    let has_fullscreen = st.windows.iter().any(|w| w.fullscreen && w.visible);

    json!({
        "workspaces": workspaces,
        "scratchpads": scratchpads,
        "windows": windows,
        "hasFullscreen": has_fullscreen,
        "overviewOpen": st.overview_open,
        "keyboardLayouts": st.keyboard_layouts,
        "currentKeyboardLayoutIndex": st.current_keyboard_layout_index,
        "currentLayoutName": st.current_layout_name(),
        "currentLayoutCode": st.current_layout_code(),
        "hasMultipleLayouts": st.has_multiple_layouts(),
    })
}

fn notif_json(n: &NotificationEntry) -> Value {
    let actions: Vec<Value> = n
        .actions
        .iter()
        .map(|a| json!({ "id": a.id, "label": a.label }))
        .collect();
    json!({
        "id": n.id,
        "appName": n.app_name,
        "desktopEntry": n.desktop_entry,
        "appIcon": n.app_icon,
        "imagePath": n.image_path,
        "hasImageData": n.image_data.is_some(),
        "attachmentPath": n.attachment_path,
        "summary": n.summary,
        "body": n.body,
        "actions": actions,
        "hasDefaultAction": n.has_default_action,
        "urgency": n.urgency,
        "timeLabel": n.time_label,
        "timeoutMs": n.timeout_ms,
    })
}

fn tray_menu_json(entry: &TrayMenuEntry) -> Value {
    let children: Vec<Value> = entry.children.iter().map(tray_menu_json).collect();
    json!({
        "id": entry.id,
        "label": entry.label,
        "iconName": entry.icon_name,
        "enabled": entry.enabled,
        "visible": entry.visible,
        "isSeparator": entry.is_separator,
        "toggleType": entry.toggle_type,
        "toggleState": entry.toggle_state,
        "children": children,
    })
}

fn apps_json(catalog: &AppCatalog) -> Value {
    let list: Vec<Value> = catalog
        .apps
        .iter()
        .filter(|a| !a.no_display)
        .map(|a| {
            let cat = bangs::category_for_categories(&a.categories);
            json!({
                "id": a.id,
                "name": a.name,
                "genericName": a.generic_name,
                "comment": a.comment,
                "icon": a.icon,
                "category": cat,
            })
        })
        .collect();
    Value::Array(list)
}

fn parse_cstr(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_send_cli_ipc(
    cmd: *const c_char,
    out_buf: *mut c_char,
    out_len: usize,
) -> c_int {
    let cmd_str = parse_cstr(cmd);
    let path = ipc_socket_path();
    let Ok(rt) = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
    else {
        return 1;
    };
    let res: anyhow::Result<String> = rt.block_on(async move {
        let mut stream = UnixStream::connect(&path).await?;
        stream.write_all(format!("{cmd_str}\n").as_bytes()).await?;
        let mut buf = Vec::new();
        let mut reader = BufReader::new(stream);
        reader.read_to_end(&mut buf).await?;
        Ok(String::from_utf8_lossy(&buf).trim_end().to_string())
    });
    match res {
        Ok(reply) => {
            if !out_buf.is_null() && out_len > 0 {
                let mut end = reply.len().min(out_len - 1);
                while end > 0 && !reply.is_char_boundary(end) {
                    end -= 1;
                }
                unsafe {
                    std::ptr::copy_nonoverlapping(reply.as_ptr(), out_buf as *mut u8, end);
                    *out_buf.add(end) = 0;
                }
            }
            0
        }
        Err(_) => 1,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_core_start(cb: EsEventCallback, user_data: *mut c_void) -> *mut EsCore {
    // Never panic on EPIPE/EIO when stderr's pipe or terminal is closed (e.g. shell restarted from a terminal).
    struct SafeStderr;
    impl std::io::Write for SafeStderr {
        fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
            let mut err = std::io::stderr().lock();
            let _ = std::io::Write::write_all(&mut err, buf);
            Ok(buf.len())
        }
        fn flush(&mut self) -> std::io::Result<()> {
            let mut err = std::io::stderr().lock();
            let _ = std::io::Write::flush(&mut err);
            Ok(())
        }
    }

    let _ = tracing_subscriber::fmt()
        .with_writer(|| SafeStderr)
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info,zbus::proxy=error,zbus::connection=warn")),
        )
        .try_init();

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("tokio runtime");
    let h = rt.handle().clone();

    let sink = CallbackSink {
        cb,
        user_data: user_data as usize,
    };

    let cfg = ShellConfig::load_or_default();
    let dark_mode = Arc::new(AtomicBool::new(cfg.appearance.dark_mode));
    let viz_enabled = Arc::new(AtomicBool::new(cfg.media.visualizer_enabled));
    let palette_rx = theme::spawn_palette_watcher(cfg.appearance.dark_mode);
    let umbriel_rx = umbriel::spawn_umbriel_watcher(&h);
    let mpris_handle = mpris::spawn_mpris(&h);
    let viz_handle = Arc::new(audio_viz::spawn_audio_visualizer());
    let audio_handle = Arc::new(audio::spawn_audio());
    let backlight_handle = Arc::new(backlight::spawn_backlight(&h));
    let upower_rx = upower::spawn_upower(&h);
    let net_handle = Arc::new(network::spawn_network(&h));
    let bt_handle = Arc::new(bluetooth::spawn_bluetooth(&h));
    let ppd_handle = Arc::new(power_profiles::spawn_power_profiles(&h));
    let notif_handle = notifications::spawn_notifications(&h);
    let cal_handle = Arc::new(calendar::spawn_calendar(&h));
    let tray_handle = tray::spawn_tray(&h);
    let bang_catalog = BangCatalog::spawn(&h);
    let wallpaper_handle = WallpaperHandle::spawn(&cfg.wallpaper, &h);
    let apps_rx = desktop::spawn_app_watcher();
    let initial_catalog = apps_rx.borrow().clone();
    let catalog = Arc::new(RwLock::new(Arc::clone(&initial_catalog)));
    let plugins_mgr = {
        let s = sink;
        PluginManager::spawn(&h, &cfg, move |v| s.emit("plugins", v))
    };
    let side_by_side = std::env::args().any(|a| a == "--side-by-side");
    let sysmon_handle = {
        let s = sink;
        expressive_core::sysmon::spawn_sysmon(&h, move |v| s.emit("sysmon", &v))
    };
    let polkit_handle = {
        let s = sink;
        expressive_core::polkit::PolkitHandle::spawn(&h, side_by_side, move |st| {
            if let Ok(v) = serde_json::to_value(st) {
                s.emit("polkit", &v);
            }
        })
    };
    let emoji_handle = expressive_core::emoji::EmojiHandle::new();
    let idle_handle = expressive_core::idle::IdleHandle::spawn(
        side_by_side,
        cfg.power.idle_lock_sec,
        cfg.power.idle_suspend_sec,
    );
    if !side_by_side {
        let boot_dark = cfg.appearance.dark_mode;
        h.spawn(async move {
            let _ = tokio::task::spawn_blocking(move || {
                expressive_core::system_theme::sync_system_color_scheme(boot_dark);
            })
            .await;
        });
    }
    let nightlight_handle = expressive_core::nightlight::NightLightHandle::spawn(
        if side_by_side { false } else { cfg.night_light.enabled },
        cfg.night_light.temperature_k,
    );
    let lock_handle = {
        let s = sink;
        expressive_core::lock::LockHandle::spawn(&h, move |st| {
            if let Ok(v) = serde_json::to_value(st) {
                s.emit("lock", &v);
            }
        })
    };
    let clipboard_handle = {
        let s = sink;
        expressive_core::clipboard::ClipboardHandle::spawn(&h, move |list| {
            if let Ok(v) = serde_json::to_value(list) {
                s.emit("clipboard", &v);
            }
        })
    };

    // Emit initial palette, config, deps, and desktop catalog synchronously so QML Frame 1 is styled!
    sink.emit("palette", &palette_json(&Palette::load(cfg.appearance.dark_mode)));
    sink.emit("config", &config_json(&cfg));
    sink.emit("deps", &deps_json(""));
    {
        let comp_sink = sink.clone();
        rt.spawn(async move {
            let state = tokio::task::spawn_blocking(
                expressive_core::compositor_config::read_compositor_state,
            )
            .await
            .unwrap_or_else(|_| json!({ "ok": false, "available": false }));
            comp_sink.emit("compositor", &state);
        });
    }
    sink.emit("apps", &apps_json(&initial_catalog));
    sink.emit("plugins", &plugins_mgr.snapshot());

    let cfg_arc = Arc::new(Mutex::new(cfg));
    let session_locking = Arc::new(AtomicBool::new(false));
    {
        let cfg_sleep = Arc::clone(&cfg_arc);
        let locking_sleep = Arc::clone(&session_locking);
        let lock_sleep = Arc::clone(&lock_handle);
        logind::spawn_prepare_for_sleep_watcher(&h, side_by_side, move || {
            trigger_session_lock_parts(&cfg_sleep, &locking_sleep, &lock_sleep)
        });
    }

    // Palette watcher
    {
        let mut rx = palette_rx;
        let dm = Arc::clone(&dark_mode);
        let s = sink;
        h.spawn(async move {
            while rx.changed().await.is_ok() {
                let pal = Palette::load(dm.load(Ordering::Relaxed));
                s.emit("palette", &palette_json(&pal));
            }
        });
    }

    // XDG `.desktop` applications watcher
    {
        let mut rx = apps_rx;
        let cat = Arc::clone(&catalog);
        let s = sink;
        h.spawn(async move {
            while rx.changed().await.is_ok() {
                let next = rx.borrow().clone();
                if let Ok(mut g) = cat.write() {
                    *g = Arc::clone(&next);
                }
                s.emit("apps", &apps_json(&next));
            }
        });
    }

    // Umbriel workspaces + windows + keyboard layouts
    {
        let mut rx = umbriel_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit("umbriel", &umbriel_json(&st));
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // MPRIS + PipeWire FFT gating
    {
        let mut rx = mpris_handle.state_rx;
        let vh = Arc::clone(&viz_handle);
        let ve = Arc::clone(&viz_enabled);
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                vh.set_active(st.is_playing && ve.load(Ordering::Relaxed));
                let players: Vec<Value> = st
                    .players
                    .iter()
                    .map(|p| {
                        json!({
                            "busName": p.bus_name,
                            "playerName": p.player_name,
                            "desktopEntry": p.desktop_entry,
                            "title": p.title,
                            "isPlaying": p.is_playing,
                        })
                    })
                    .collect();
                s.emit(
                    "media",
                    &json!({
                        "hasPlayer": st.has_player(),
                        "busName": st.bus_name,
                        "playerName": st.player_name,
                        "desktopEntry": st.desktop_entry,
                        "title": st.title,
                        "artist": st.artist,
                        "artUrl": st.art_url,
                        "localArtPath": st.local_art_path,
                        "isPlaying": st.is_playing,
                        "canGoNext": st.can_go_next,
                        "canGoPrevious": st.can_go_previous,
                        "canSeek": st.can_seek,
                        "lengthSec": st.length_sec,
                        "positionSec": st.position_sec,
                        "progress": st.progress(),
                        "players": players,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // 24-band FFT spectrum
    {
        let mut rx = viz_handle.spectrum_rx.clone();
        let s = sink;
        h.spawn(async move {
            while rx.changed().await.is_ok() {
                let arr = *rx.borrow();
                let vals: Vec<f32> = arr.to_vec();
                s.emit("spectrum", &json!(vals));
            }
        });
    }

    // Audio (PipeWire-Pulse)
    {
        let mut rx = audio_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                let sinks: Vec<Value> = st
                    .sinks
                    .iter()
                    .map(|d| json!({ "name": d.name, "description": d.description, "isDefault": d.is_default }))
                    .collect();
                let sources: Vec<Value> = st
                    .sources
                    .iter()
                    .map(|d| json!({ "name": d.name, "description": d.description, "isDefault": d.is_default }))
                    .collect();
                let streams: Vec<Value> = st
                    .app_streams
                    .iter()
                    .map(|a| json!({ "index": a.index, "name": a.name, "volume": a.volume, "muted": a.muted }))
                    .collect();
                s.emit(
                    "audio",
                    &json!({
                        "connected": st.connected,
                        "volume": st.volume,
                        "muted": st.muted,
                        "micVolume": st.mic_volume,
                        "micMuted": st.mic_muted,
                        "defaultSink": st.default_sink,
                        "defaultSource": st.default_source,
                        "sinks": sinks,
                        "sources": sources,
                        "appStreams": streams,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // Backlight
    {
        let mut rx = backlight_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit(
                    "backlight",
                    &json!({
                        "available": st.available,
                        "device": st.device,
                        "brightness": st.brightness,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // UPower Battery
    {
        let mut rx = upower_rx;
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit(
                    "battery",
                    &json!({
                        "hasBattery": st.has_battery,
                        "percent": st.percent,
                        "charging": st.charging,
                        "full": st.full,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // NetworkManager
    {
        let mut rx = net_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                let nets: Vec<Value> = st
                    .networks
                    .iter()
                    .map(|n| {
                        json!({
                            "ssid": n.ssid,
                            "strength": n.strength,
                            "secured": n.secured,
                            "active": n.active,
                            "known": n.known,
                            "apPath": n.ap_path,
                        })
                    })
                    .collect();
                s.emit(
                    "network",
                    &json!({
                        "hasWifi": st.has_wifi,
                        "wifiEnabled": st.wifi_enabled,
                        "wifiConnected": st.wifi_connected,
                        "activeSsid": st.active_ssid,
                        "wifiStrength": st.wifi_strength,
                        "ethernetConnected": st.ethernet_connected,
                        "scanning": st.scanning,
                        "hotspotActive": st.hotspot_active,
                        "hotspotSsid": st.hotspot_ssid,
                        "hotspotPassword": st.hotspot_password,
                        "connectingSsid": st.connecting_ssid,
                        "statusMsg": st.status_msg,
                        "networks": nets,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // BlueZ
    {
        let mut rx = bt_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                let devs: Vec<Value> = st
                    .devices
                    .iter()
                    .map(|d| {
                        json!({
                            "path": d.path,
                            "address": d.address,
                            "name": d.name,
                            "icon": d.icon,
                            "connected": d.connected,
                            "paired": d.paired,
                        })
                    })
                    .collect();
                s.emit(
                    "bluetooth",
                    &json!({
                        "available": st.available,
                        "powered": st.powered,
                        "discovering": st.discovering,
                        "connectedName": st.connected_name,
                        "devices": devs,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // Power Profiles
    {
        let mut rx = ppd_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit(
                    "power",
                    &json!({
                        "available": st.available,
                        "active": st.active,
                        "profiles": st.profiles,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // Notifications history + live toast events
    {
        let mut rx = notif_handle.history_rx.clone();
        let nh = Arc::clone(&notif_handle);
        let s = sink;
        h.spawn(async move {
            loop {
                let list: Vec<Value> = rx.borrow().iter().map(notif_json).collect();
                s.emit(
                    "notifications",
                    &json!({
                        "dnd": nh.dnd(),
                        "count": list.len(),
                        "items": list,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }
    {
        let mut ev_rx = notif_handle.subscribe_events();
        let s = sink;
        h.spawn(async move {
            loop {
                match ev_rx.recv().await {
                    Ok(NotificationEvent::Added(entry)) => {
                        s.emit("toast", &json!({ "kind": "added", "entry": notif_json(&entry) }));
                    }
                    Ok(NotificationEvent::Closed(id)) => {
                        s.emit("toast", &json!({ "kind": "closed", "id": id }));
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                }
            }
        });
    }

    // System Tray (SNI)
    {
        let mut rx = tray_handle.items_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let items: Vec<Value> = rx
                    .borrow()
                    .iter()
                    .map(|it| {
                        json!({
                            "key": it.key,
                            "service": it.service,
                            "objectPath": it.object_path,
                            "id": it.id,
                            "title": it.title,
                            "iconName": it.icon_name,
                            "iconThemePath": it.icon_theme_path,
                            "hasPixmap": it.pixmap.is_some(),
                            "menuPath": it.menu_path,
                        })
                    })
                    .collect();
                s.emit("tray", &Value::Array(items));
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // Calendar
    {
        let mut rx = cal_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit(
                    "calendar",
                    &json!({
                        "connected": st.connected,
                        "accountEmail": st.account_email,
                        "syncing": st.syncing,
                        "events": st.events,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // Wallpaper
    {
        let mut rx = wallpaper_handle.state_rx.clone();
        let s = sink;
        h.spawn(async move {
            loop {
                let st = rx.borrow().clone();
                s.emit(
                    "wallpaper",
                    &json!({
                        "current": st.current,
                        "wallpapers": st.wallpapers,
                        "hasAwww": st.has_awww,
                        "useAwww": st.use_awww,
                        "autoRotate": st.auto_rotate,
                    }),
                );
                if rx.changed().await.is_err() {
                    break;
                }
            }
        });
    }

    // 1 Hz live PSS / RSS stats
    {
        let s = sink;
        h.spawn(async move {
            let mut tick = tokio::time::interval(std::time::Duration::from_secs(2));
            loop {
                tick.tick().await;
                let (pss, rss) = expressive_core::read_self_memory_mib();
                s.emit("stats", &json!({ "pss": pss, "rss": rss }));
            }
        });
    }

    // Unix IPC server
    {
        let s = sink;
        let nh = Arc::clone(&notif_handle);
        let pm = Arc::clone(&plugins_mgr);
        let cfg_ipc = Arc::clone(&cfg_arc);
        let sbs_ipc = side_by_side;
        h.spawn(async move {
            let path = ipc_socket_path();
            if sbs_ipc && std::os::unix::net::UnixStream::connect(&path).is_ok() {
                tracing::info!(
                    "IPC socket {} already owned by another expd instance; side-by-side skipping bind",
                    path.display()
                );
                return;
            }
            let _ = std::fs::remove_file(&path);
            let Ok(listener) = UnixListener::bind(&path) else {
                tracing::warn!("Failed to bind IPC socket at {}", path.display());
                return;
            };
            loop {
                let Ok((stream, _)) = listener.accept().await else {
                    continue;
                };
                let nh_c = Arc::clone(&nh);
                let pm_c = Arc::clone(&pm);
                let cfg_c = Arc::clone(&cfg_ipc);
                tokio::spawn(async move {
                    let (r, mut w) = stream.into_split();
                    let mut reader = BufReader::new(r);
                    let mut line = String::new();
                    if reader.read_line(&mut line).await.is_ok() {
                        let raw = line.trim();
                        let cmd = raw.to_lowercase();
                        let reply = if raw == "plugin" || raw.starts_with("plugin ") {
                            let parts: Vec<&str> = raw.split_whitespace().collect();
                            match parts.as_slice() {
                                ["plugin", "list"] => format!("{}\n", pm_c.format_list()),
                                ["plugin", "reload"] => {
                                    let snap_cfg = cfg_c.lock().ok().map(|c| c.clone());
                                    if let Some(c) = snap_cfg {
                                        let snap = pm_c.reload(&c);
                                        s.emit("plugins", &snap);
                                        s.emit("clearQmlCache", &json!({}));
                                        "ok:reloaded\n".to_string()
                                    } else {
                                        "err:config lock failed\n".to_string()
                                    }
                                }
                                ["plugin", "reload", id] => {
                                    let snap_cfg = cfg_c.lock().ok().map(|c| c.clone());
                                    if let Some(c) = snap_cfg {
                                        match pm_c.reload_one(id, &c) {
                                            Ok(snap) => {
                                                s.emit("plugins", &snap);
                                                s.emit("clearQmlCache", &json!({}));
                                                format!("ok:reloaded:{id}\n")
                                            }
                                            Err(e) => format!("err:{e}\n"),
                                        }
                                    } else {
                                        "err:config lock failed\n".to_string()
                                    }
                                }
                                ["plugin", "validate", path] => {
                                    match plugins::validate_plugin_dir(std::path::Path::new(path)) {
                                        Ok(msg) => format!("{msg}\n"),
                                        Err(e) => format!("err:{e}\n"),
                                    }
                                }
                                ["plugin", "call", id, cmd_name, rest @ ..] => {
                                    let extra: Vec<String> = rest.iter().map(|x| (*x).to_string()).collect();
                                    match pm_c.call_ipc(id, cmd_name, extra.clone()).await {
                                        Ok(plugins::IpcOutcome::Reply(out)) => format!("{out}\n"),
                                        Ok(plugins::IpcOutcome::EmitQml) => {
                                            s.emit(
                                                "pluginIpc",
                                                &json!({
                                                    "pluginId": id,
                                                    "command": cmd_name,
                                                    "args": extra,
                                                }),
                                            );
                                            format!("ok:{id}:{cmd_name}\n")
                                        }
                                        Err(e) => format!("err:{e}\n"),
                                    }
                                }
                                ["plugin", "enable", id] => {
                                    let id_s = (*id).to_string();
                                    let snap_cfg = cfg_c.lock().ok().map(|mut c| {
                                        if !c.plugins.enabled.contains(&id_s) {
                                            c.plugins.enabled.push(id_s.clone());
                                            let _ = c.save();
                                            s.emit("config", &config_json(&c));
                                        }
                                        c.clone()
                                    });
                                    if let Some(c) = snap_cfg {
                                        let snap = pm_c.reload(&c);
                                        s.emit("plugins", &snap);
                                        format!("ok:enabled:{id_s}\n")
                                    } else {
                                        "err:config lock failed\n".to_string()
                                    }
                                }
                                ["plugin", "disable", id] => {
                                    let id_s = (*id).to_string();
                                    let snap_cfg = cfg_c.lock().ok().map(|mut c| {
                                        c.plugins.enabled.retain(|x| x != &id_s);
                                        let _ = c.save();
                                        s.emit("config", &config_json(&c));
                                        c.clone()
                                    });
                                    if let Some(c) = snap_cfg {
                                        let snap = pm_c.reload(&c);
                                        s.emit("plugins", &snap);
                                        format!("ok:disabled:{id_s}\n")
                                    } else {
                                        "err:config lock failed\n".to_string()
                                    }
                                }
                                ["plugin", "refresh", id] => match pm_c.refresh(id, None) {
                                    Ok(()) => format!("ok:refreshed:{id}\n"),
                                    Err(e) => format!("err:{e}\n"),
                                },
                                ["plugin", "refresh", id, slot] => {
                                    match pm_c.refresh(id, Some(slot)) {
                                        Ok(()) => format!("ok:refreshed:{id}:{slot}\n"),
                                        Err(e) => format!("err:{e}\n"),
                                    }
                                }
                                _ => "err:usage: expd plugin <list|validate <path>|enable <id>|disable <id>|reload [id]|refresh <id> [slotId]|call <id> <cmd> [args...]>\n".to_string(),
                            }
                        } else {
                            match cmd.as_str() {
                                "help" => {
                                    "usage: expd <toggle|launcher|wallpapers|session|settings|qs|close|screenshot|record|stop-record|colorpicker|clipboard|emoji|lock|dock|dock-mode|widgets|widgets-edit|plugin|stats|test-notification|test-polkit|quit|help|completions>\n".to_string()
                                }
                                "stats" => {
                                    let (pss, rss) = expressive_core::read_self_memory_mib();
                                    format!("pss={pss:.1}MiB rss={rss:.1}MiB\n")
                                }
                                "test-notification" | "testnotification" => {
                                    nh_c.push_local(
                                        "expd",
                                        "dialog-information",
                                        "Hello from expd!",
                                        "Native Rust D-Bus + Qt6/QML host is live.",
                                    )
                                    .await;
                                    "ok:sent\n".to_string()
                                }
                                other => {
                                    s.emit("ipc", &json!({ "command": other }));
                                    format!("ok:{other}\n")
                                }
                            }
                        };
                        let _ = w.write_all(reply.as_bytes()).await;
                    }
                });
            }
        });
    }

    let core = Box::new(EsCore {
        rt,
        sink,
        cfg: cfg_arc,
        dark_mode,
        viz_enabled,
        catalog,
        bangs: bang_catalog,
        audio: audio_handle,
        viz: viz_handle,
        backlight: backlight_handle,
        network: net_handle,
        bluetooth: bt_handle,
        power: ppd_handle,
        notifications: notif_handle,
        calendar: cal_handle,
        tray: tray_handle,
        wallpaper: wallpaper_handle,
        sysmon: sysmon_handle,
        polkit: polkit_handle,
        clipboard: clipboard_handle,
        emoji: emoji_handle,
        idle: idle_handle,
        nightlight: nightlight_handle,
        plugins: plugins_mgr,
        session_locking,
        lock: lock_handle,
        mpris_cmd_tx: mpris_handle.cmd_tx,
        umbriel_rx,
        last_cycled: Arc::new(Mutex::new(HashMap::new())),
    });

    Box::into_raw(core)
}

#[unsafe(no_mangle)]
pub extern "C" fn es_core_dispatch(
    core: *mut EsCore,
    action: *const c_char,
    payload_json: *const c_char,
) {
    if core.is_null() {
        return;
    }
    let core = unsafe { &*core };
    let act = parse_cstr(action);
    let raw = parse_cstr(payload_json);
    let payload: Value = serde_json::from_str(&raw).unwrap_or(Value::Null);
    let h = core.rt.handle();

    match act.as_str() {
        // Umbriel compositor IPC
        "umbriel.focusWorkspace" => {
            if let Some(idx) = payload.get("index").and_then(Value::as_i64) {
                h.spawn(async move {
                    let _ = umbriel::switch_workspace(idx as i32).await;
                });
            }
        }
        "umbriel.prevWorkspace" => {
            h.spawn(async {
                let _ = umbriel::send_action("workspace-prev").await;
            });
        }
        "umbriel.nextWorkspace" => {
            h.spawn(async {
                let _ = umbriel::send_action("workspace-next").await;
            });
        }
        "umbriel.toggleOverview" => {
            h.spawn(async {
                let _ = umbriel::toggle_overview().await;
            });
        }
        "umbriel.nextKeyboardLayout" => {
            h.spawn(async {
                let _ = umbriel::send_action("keyboard-layout-next").await;
            });
        }
        "umbriel.focusWindow" => {
            if let Some(id) = payload.get("id").and_then(Value::as_str) {
                let id = id.to_string();
                h.spawn(async move {
                    let _ = umbriel::focus_window(&id).await;
                });
            }
        }
        "umbriel.closeWindow" => {
            if let Some(id) = payload.get("id").and_then(Value::as_str) {
                let id = id.to_string();
                h.spawn(async move {
                    let _ = umbriel::close_window(&id).await;
                });
            }
        }
        "umbriel.toggleScratchpad" => {
            if let Some(name) = payload.get("name").and_then(Value::as_str) {
                let name = name.to_string();
                h.spawn(async move {
                    let _ = umbriel::toggle_scratchpad(&name).await;
                });
            }
        }
        "umbriel.switchKeyboardLayout" => {
            if let Some(idx) = payload.get("index").and_then(Value::as_u64) {
                let (cur, count) = {
                    let st = core.umbriel_rx.borrow();
                    (st.current_keyboard_layout_index, st.keyboard_layouts.len())
                };
                h.spawn(async move {
                    umbriel::select_keyboard_layout(cur, idx as usize, count).await;
                });
            }
        }

        // Audio
        "audio.setVolume" => {
            if let Some(v) = payload.get("value").and_then(Value::as_f64) {
                core.audio.set_volume(v);
            }
        }
        "audio.toggleMute" => core.audio.toggle_mute(),
        "audio.toggleMicMute" => core.audio.toggle_mic_mute(),
        "audio.setDefaultSink" => {
            if let Some(n) = payload.get("name").and_then(Value::as_str) {
                core.audio.set_default_sink(n.to_string());
            }
        }
        "audio.setAppVolume" => {
            if let (Some(idx), Some(v)) = (
                payload.get("index").and_then(Value::as_u64),
                payload.get("value").and_then(Value::as_f64),
            ) {
                core.audio.set_app_volume(idx as u32, v);
            }
        }
        "audio.toggleAppMute" => {
            if let Some(idx) = payload.get("index").and_then(Value::as_u64) {
                core.audio.toggle_app_mute(idx as u32);
            }
        }

        // Backlight
        "backlight.set" => {
            if let Some(v) = payload.get("value").and_then(Value::as_f64) {
                core.backlight.set_brightness(v);
            }
        }

        // Media (MPRIS)
        "media.togglePlay" => {
            let _ = core.mpris_cmd_tx.send(MediaCommand::TogglePlay);
        }
        "media.next" => {
            let _ = core.mpris_cmd_tx.send(MediaCommand::Next);
        }
        "media.prev" => {
            let _ = core.mpris_cmd_tx.send(MediaCommand::Previous);
        }
        "media.seek" => {
            if let Some(f) = payload.get("fraction").and_then(Value::as_f64) {
                let _ = core.mpris_cmd_tx.send(MediaCommand::SeekFraction(f));
            }
        }
        "media.selectPlayer" => {
            if let Some(b) = payload.get("busName").and_then(Value::as_str) {
                let _ = core
                    .mpris_cmd_tx
                    .send(MediaCommand::SelectPlayer(b.to_string()));
            }
        }
        "media.setVisualizer" => {
            let en = payload
                .get("enabled")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            core.viz_enabled.store(en, Ordering::Relaxed);
            if !en {
                core.viz.set_active(false);
            }
            if let Ok(mut c) = core.cfg.lock() {
                c.media.visualizer_enabled = en;
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }

        // Network / Bluetooth / Power
        "network.toggleWifi" => core.network.toggle_wifi(),
        "network.scan" => core.network.request_scan(),
        "network.disconnect" => core.network.disconnect_wifi(),
        "network.startHotspot" => {
            let ssid = payload
                .get("ssid")
                .and_then(Value::as_str)
                .map(String::from);
            let pw = payload
                .get("password")
                .and_then(Value::as_str)
                .map(String::from);
            core.network.start_hotspot(ssid, pw);
        }
        "network.stopHotspot" => core.network.stop_hotspot(),
        "network.connect" => {
            if let (Some(ap), Some(ssid)) = (
                payload.get("apPath").and_then(Value::as_str),
                payload.get("ssid").and_then(Value::as_str),
            ) {
                let pw = payload
                    .get("password")
                    .and_then(Value::as_str)
                    .map(String::from);
                core.network.connect(ap.to_string(), ssid.to_string(), pw);
            }
        }
        "bluetooth.togglePower" => core.bluetooth.toggle_power(),
        "bluetooth.setDiscovery" => {
            let on = payload.get("on").and_then(Value::as_bool).unwrap_or(false);
            core.bluetooth.set_discovery(on);
        }
        "bluetooth.connect" => {
            if let Some(p) = payload.get("path").and_then(Value::as_str) {
                core.bluetooth.connect(p.to_string());
            }
        }
        "bluetooth.disconnect" => {
            if let Some(p) = payload.get("path").and_then(Value::as_str) {
                core.bluetooth.disconnect(p.to_string());
            }
        }
        "power.cycle" => core.power.cycle(),

        // Notifications
        "notifications.toggleDnd" => {
            let next = !core.notifications.dnd();
            core.notifications.set_dnd(next);
            let list: Vec<Value> = core
                .notifications
                .history_rx
                .borrow()
                .iter()
                .map(notif_json)
                .collect();
            core.sink.emit(
                "notifications",
                &json!({ "dnd": next, "count": list.len(), "items": list }),
            );
        }
        "notifications.dismiss" => {
            if let Some(id) = payload.get("id").and_then(Value::as_u64) {
                let nh = Arc::clone(&core.notifications);
                h.spawn(async move {
                    nh.dismiss(id as u32).await;
                });
            }
        }
        "notifications.clearAll" => {
            let nh = Arc::clone(&core.notifications);
            h.spawn(async move {
                nh.clear_all().await;
            });
        }
        "notifications.invokeAction" => {
            if let (Some(id), Some(act_id)) = (
                payload.get("id").and_then(Value::as_u64),
                payload.get("actionId").and_then(Value::as_str),
            ) {
                let nh = Arc::clone(&core.notifications);
                let act_s = act_id.to_string();
                h.spawn(async move {
                    nh.invoke_action(id as u32, &act_s).await;
                });
            }
        }
        "notifications.test" => {
            let nh = Arc::clone(&core.notifications);
            h.spawn(async move {
                nh.push_local(
                    "expd",
                    "dialog-information",
                    "Test Notification",
                    "Native Rust D-Bus + Qt6/QML host.",
                )
                .await;
            });
        }

        // System Tray
        "tray.activate" => {
            if let (Some(svc), Some(path)) = (
                payload.get("service").and_then(Value::as_str),
                payload.get("objectPath").and_then(Value::as_str),
            ) {
                core.tray.activate(svc.to_string(), path.to_string());
            }
        }
        "tray.fetchMenu" => {
            if let (Some(key), Some(svc), Some(menu_path)) = (
                payload.get("key").and_then(Value::as_str),
                payload.get("service").and_then(Value::as_str),
                payload.get("menuPath").and_then(Value::as_str),
            ) {
                let key_s = key.to_string();
                let svc_s = svc.to_string();
                let mp_s = menu_path.to_string();
                let x = payload.get("x").and_then(Value::as_f64).unwrap_or(0.0);
                let s = core.sink;
                h.spawn(async move {
                    let entries = TrayHandle::fetch_menu(&svc_s, &mp_s).await;
                    let items: Vec<Value> = entries.iter().map(tray_menu_json).collect();
                    s.emit(
                        "trayMenu",
                        &json!({
                            "key": key_s,
                            "service": svc_s,
                            "menuPath": mp_s,
                            "x": x,
                            "items": items,
                        }),
                    );
                });
            }
        }
        "tray.invokeMenuItem" => {
            if let (Some(svc), Some(mp), Some(id)) = (
                payload.get("service").and_then(Value::as_str),
                payload.get("menuPath").and_then(Value::as_str),
                payload.get("id").and_then(Value::as_i64),
            ) {
                core.tray
                    .invoke_menu_item(svc.to_string(), mp.to_string(), id as i32);
            }
        }

        // Calendar
        "calendar.refresh" => core.calendar.refresh_now(),

        // Theme
        "theme.toggleDark" => {
            let next = !core.dark_mode.load(Ordering::Relaxed);
            core.dark_mode.store(next, Ordering::Relaxed);
            let pal = Palette::load(next);
            core.sink.emit("palette", &palette_json(&pal));
            let enabled_tpls = if let Ok(mut c) = core.cfg.lock() {
                c.appearance.dark_mode = next;
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                c.appearance.enabled_templates.clone()
            } else {
                Vec::new()
            };
            h.spawn(async move {
                let _ = tokio::task::spawn_blocking(move || {
                    expressive_core::system_theme::sync_system_color_scheme(next);
                    if !enabled_tpls.is_empty() {
                        let mode = if next { "dark" } else { "light" };
                        expressive_core::templates::apply_enabled_templates(
                            &enabled_tpls,
                            Some(mode),
                        );
                    }
                })
                .await;
            });
        }

        // Dock & Apps
        "dock.setMode" => {
            if let Some(m) = payload.get("mode").and_then(Value::as_str)
                && let Ok(mut c) = core.cfg.lock()
            {
                c.dock.mode = m.to_string();
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "dock.pinAppAt" => {
            if let Some(app_id) = payload.get("appId").and_then(Value::as_str)
                && let Ok(mut c) = core.cfg.lock()
            {
                let mut idx = payload
                    .get("index")
                    .and_then(Value::as_u64)
                    .map(|v| v as usize)
                    .unwrap_or(c.dock.pinned_apps.len());
                if let Some(old) = c
                    .dock
                    .pinned_apps
                    .iter()
                    .position(|p| p.eq_ignore_ascii_case(app_id))
                {
                    c.dock.pinned_apps.remove(old);
                    if old < idx {
                        idx = idx.saturating_sub(1);
                    }
                }
                let target = idx.min(c.dock.pinned_apps.len());
                c.dock.pinned_apps.insert(target, app_id.to_string());
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "dock.unpinApp" => {
            if let Some(app_id) = payload.get("appId").and_then(Value::as_str)
                && let Ok(mut c) = core.cfg.lock()
            {
                c.dock
                    .pinned_apps
                    .retain(|p| !p.eq_ignore_ascii_case(app_id));
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "dock.activateApp" => {
            if let Some(app_id) = payload.get("appId").and_then(Value::as_str) {
                let st = core.umbriel_rx.borrow().clone();
                let mut wins: Vec<_> = st
                    .windows
                    .iter()
                    .filter(|w| w.scratchpad.is_empty() && w.app_id.eq_ignore_ascii_case(app_id))
                    .cloned()
                    .collect();
                wins.sort_by(|a, b| a.id.cmp(&b.id));
                if !wins.is_empty() {
                    let cur_idx = wins.iter().position(|w| w.active).or_else(|| {
                        let last = core.last_cycled.lock().ok()?.get(app_id).cloned()?;
                        wins.iter().position(|w| w.id == last)
                    });
                    let next_idx = cur_idx.map(|i| (i + 1) % wins.len()).unwrap_or(0);
                    let target_id = wins[next_idx].id.clone();
                    if let Ok(mut m) = core.last_cycled.lock() {
                        m.insert(app_id.to_string(), target_id.clone());
                    }
                    h.spawn(async move {
                        let _ = umbriel::focus_window(&target_id).await;
                    });
                } else if let Some(app) = core
                    .catalog
                    .read()
                    .ok()
                    .and_then(|c| c.lookup(app_id).cloned())
                {
                    desktop::launch_desktop_app(&app, &[]);
                } else {
                    desktop::launch_shell_command(app_id);
                }
            }
        }
        "launcher.launch" => {
            if let Some(app_id) = payload.get("appId").and_then(Value::as_str) {
                if let Ok(mut c) = core.cfg.lock() {
                    *c.launcher
                        .launch_counts
                        .entry(app_id.to_string())
                        .or_insert(0) += 1;
                    let _ = c.save();
                    core.sink.emit("config", &config_json(&c));
                }
                if let Some(app) = core
                    .catalog
                    .read()
                    .ok()
                    .and_then(|c| c.lookup(app_id).cloned())
                {
                    desktop::launch_desktop_app(&app, &[]);
                } else {
                    desktop::launch_shell_command(app_id);
                }
            }
        }
        "launcher.runShell" => {
            if let Some(cmd) = payload.get("cmd").and_then(Value::as_str) {
                desktop::launch_shell_command(cmd);
            }
        }
        "launcher.runTerminal" => {
            if let Some(cmd) = payload.get("cmd").and_then(Value::as_str) {
                desktop::launch_in_terminal(cmd);
            }
        }
        "launcher.openUrl" => {
            if let Some(url) = payload.get("url").and_then(Value::as_str) {
                desktop::open_url(url);
            }
        }
        "launcher.evalBangOrMath" => {
            let query = payload.get("query").and_then(Value::as_str).unwrap_or("");
            let trimmed = query.trim();
            let math = bangs::eval_math(trimmed);
            let parsed = core.bangs.parse(trimmed);
            let bang_val = parsed.as_ref().map(|p| {
                let resolved = p.entry.as_ref().map(|e| {
                    json!({
                        "name": e.name,
                        "url": BangCatalog::resolve_url(e, &p.query),
                    })
                });
                json!({
                    "trigger": p.trigger,
                    "query": p.query,
                    "atStart": p.at_start,
                    "entry": resolved,
                })
            });
            let suggestions: Vec<Value> = if trimmed == "!" {
                core.bangs
                    .suggest("", 12)
                    .into_iter()
                    .map(|s| json!({ "trigger": s.trigger, "name": s.name }))
                    .collect()
            } else if let Some(p) = &parsed
                && p.at_start
                && p.query.is_empty()
            {
                core.bangs
                    .suggest(&p.trigger, 12)
                    .into_iter()
                    .map(|s| json!({ "trigger": s.trigger, "name": s.name }))
                    .collect()
            } else {
                Vec::new()
            };
            core.sink.emit(
                "launcherEval",
                &json!({
                    "query": query,
                    "math": math,
                    "bang": bang_val,
                    "suggestions": suggestions,
                }),
            );
        }

        // System monitor (always sampled; shipped to the UI only while viewing)
        "sysmon.start" => core.sysmon.set_viewing(true),
        "sysmon.stop" => core.sysmon.set_viewing(false),
        "sysmon.widgetsStart" => core.sysmon.set_widgets_viewing(true),
        "sysmon.widgetsStop" => core.sysmon.set_widgets_viewing(false),

        // Generic live config updates (persisted to config.toml and re-emitted to QML)
        "config.set" => {
            if let Ok(mut c) = core.cfg.lock() {
                if let Some(v) = payload.get("use24hClock").and_then(Value::as_bool) {
                    c.appearance.use_24h_clock = v;
                }
                if let Some(v) = payload.get("fontSans").and_then(Value::as_str)
                    && !v.trim().is_empty()
                {
                    c.appearance.font_sans = v.trim().to_string();
                }
                if let Some(v) = payload.get("fontMono").and_then(Value::as_str)
                    && !v.trim().is_empty()
                {
                    c.appearance.font_mono = v.trim().to_string();
                }
                if let Some(v) = payload.get("sortByUsage").and_then(Value::as_bool) {
                    c.launcher.sort_by_usage = v;
                }
                if let Some(v) = payload.get("wallpaperDir").and_then(Value::as_str)
                    && !v.trim().is_empty()
                {
                    let dir_s = v.trim().to_string();
                    c.wallpaper.dir = dir_s.clone();
                    core.wallpaper.set_dir(&dir_s);
                }
                if let Some(v) = payload.get("rotateIntervalSec").and_then(Value::as_u64) {
                    let sec = v.clamp(30, 86_400);
                    c.wallpaper.rotate_interval_sec = sec;
                    core.wallpaper.set_rotate_interval(sec);
                }
                if let Some(v) = payload.get("rotateOrder").and_then(Value::as_str)
                    && (v == "random" || v == "alphabetical")
                {
                    c.wallpaper.rotate_order = v.to_string();
                    core.wallpaper.set_rotate_order(v);
                }
                if let Some(v) = payload.get("colorScheme").and_then(Value::as_str)
                    && v.starts_with("scheme-")
                {
                    c.wallpaper.color_scheme = v.to_string();
                    let dark = core.dark_mode.load(Ordering::Relaxed);
                    core.wallpaper.set_color_scheme(v, dark);
                }
                if let Some(v) = payload.get("dockTooltips").and_then(Value::as_str)
                    && matches!(v, "none" | "name" | "window")
                {
                    c.dock.tooltips = v.to_string();
                }
                if let Some(arr) = payload.get("topBarItems").and_then(Value::as_array) {
                    let list: Vec<String> = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|s| s.to_string())
                        .collect();
                    if !list.is_empty() {
                        c.bar.top_bar_items = list;
                    }
                }
                let mut touched_bar_sections = false;
                if let Some(arr) = payload.get("topBarLeft").and_then(Value::as_array) {
                    c.bar.top_bar_left = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|s| s.to_string())
                        .collect();
                    touched_bar_sections = true;
                }
                if let Some(arr) = payload.get("topBarCenter").and_then(Value::as_array) {
                    c.bar.top_bar_center = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|s| s.to_string())
                        .collect();
                    touched_bar_sections = true;
                }
                if let Some(arr) = payload.get("topBarRight").and_then(Value::as_array) {
                    c.bar.top_bar_right = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|s| s.to_string())
                        .collect();
                    touched_bar_sections = true;
                }
                if touched_bar_sections {
                    c.bar.normalize_top_bar_sections();
                }
                if let Some(v) = payload.get("barHeight").and_then(Value::as_u64) {
                    c.bar.height = (v as u32).clamp(26, 56);
                }
                if let Some(v) = payload.get("barEdgeMargin").and_then(Value::as_u64) {
                    c.bar.edge_margin = (v as u32).clamp(0, 48);
                }
                if let Some(v) = payload.get("barSectionSpacing").and_then(Value::as_u64) {
                    c.bar.section_spacing = (v as u32).clamp(0, 24);
                }
                if let Some(v) = payload.get("barPosition").and_then(Value::as_str)
                    && matches!(v, "top" | "bottom")
                {
                    c.bar.position = v.to_string();
                }
                if let Some(v) = payload.get("barBgStyle").and_then(Value::as_str)
                    && matches!(v, "gradient" | "solid" | "floating" | "transparent")
                {
                    c.bar.bg_style = v.to_string();
                }
                if let Some(v) = payload.get("barBgOpacity").and_then(Value::as_f64) {
                    c.bar.bg_opacity = v.clamp(0.0, 1.0);
                }
                if let Some(v) = payload.get("barPillOpacity").and_then(Value::as_f64) {
                    c.bar.pill_opacity = v.clamp(0.0, 1.0);
                }
                if let Some(v) = payload.get("barPillRadius").and_then(Value::as_i64) {
                    c.bar.pill_radius = if v < 0 { -1 } else { (v as i32).clamp(0, 24) };
                }
                if let Some(v) = payload.get("barPillBorderWidth").and_then(Value::as_u64) {
                    c.bar.pill_border_width = (v as u32).clamp(0, 6);
                }
                if let Some(v) = payload.get("barPillSurfaceMode").and_then(Value::as_str)
                    && matches!(v, "default" | "filled" | "border")
                {
                    c.bar.pill_surface_mode = v.to_string();
                }
                if let Some(obj) = payload.get("barPillOverrideSet").and_then(Value::as_object)
                    && let Some(id) = obj.get("id").and_then(Value::as_str)
                    && expressive_core::config::ALL_TOP_BAR_ITEMS.contains(&id)
                {
                    let entry = c.bar.pill_overrides.entry(id.to_string()).or_default();
                    if let Some(s) = obj.get("surface").and_then(Value::as_str)
                        && matches!(s, "" | "none" | "filled" | "border")
                    {
                        entry.surface = s.to_string();
                    }
                    if let Some(bw) = obj.get("borderWidth").and_then(Value::as_i64) {
                        entry.border_width = if bw < 0 { -1 } else { (bw as i32).clamp(0, 6) };
                    }
                    if let Some(bt) = obj.get("bgTone").and_then(Value::as_str)
                        && matches!(
                            bt,
                            "" | "surface"
                                | "primary"
                                | "primaryContainer"
                                | "secondary"
                                | "secondaryContainer"
                                | "tertiary"
                        )
                    {
                        entry.bg_tone = bt.to_string();
                    }
                    if entry.surface.is_empty()
                        && entry.border_width < 0
                        && entry.bg_tone.is_empty()
                    {
                        c.bar.pill_overrides.remove(id);
                    }
                }
                if let Some(v) = payload.get("mediaDynamicColor").and_then(Value::as_bool) {
                    c.bar.media_dynamic_color = v;
                }
                if let Some(v) = payload.get("clockShowSeconds").and_then(Value::as_bool) {
                    c.bar.clock_show_seconds = v;
                }
                if let Some(v) = payload.get("clockShowDate").and_then(Value::as_bool) {
                    c.bar.clock_show_date = v;
                }
                if let Some(v) = payload.get("clockDateFormat").and_then(Value::as_str)
                    && matches!(v, "short" | "numeric" | "iso" | "weekday" | "custom")
                {
                    c.bar.clock_date_format = v.to_string();
                }
                if let Some(v) = payload.get("clockStrftime").and_then(Value::as_str) {
                    let s: String = v.chars().take(128).collect();
                    c.bar.clock_strftime = s;
                }
                if let Some(v) = payload.get("wsHideEmpty").and_then(Value::as_bool) {
                    c.bar.ws_hide_empty = v;
                }
                if let Some(v) = payload.get("wsShowScratchpads").and_then(Value::as_bool) {
                    c.bar.ws_show_scratchpads = v;
                }
                if let Some(v) = payload.get("wsScrollSwitch").and_then(Value::as_bool) {
                    c.bar.ws_scroll_switch = v;
                }
                if let Some(v) = payload.get("mediaAlwaysShow").and_then(Value::as_bool) {
                    c.bar.media_always_show = v;
                }
                if let Some(v) = payload.get("mediaShowArtist").and_then(Value::as_bool) {
                    c.bar.media_show_artist = v;
                }
                if let Some(v) = payload.get("mediaMaxWidth").and_then(Value::as_u64) {
                    c.bar.media_max_width = (v as u32).clamp(100, 360);
                }
                if let Some(v) = payload.get("mediaShowPlayControls").and_then(Value::as_bool) {
                    c.bar.media_show_play_controls = v;
                }
                if let Some(v) = payload.get("statusShowAudio").and_then(Value::as_bool) {
                    c.bar.status_show_audio = v;
                }
                if let Some(v) = payload.get("statusShowNetwork").and_then(Value::as_bool) {
                    c.bar.status_show_network = v;
                }
                if let Some(v) = payload.get("statusShowBluetooth").and_then(Value::as_bool) {
                    c.bar.status_show_bluetooth = v;
                }
                if let Some(v) = payload.get("statusShowBattery").and_then(Value::as_bool) {
                    c.bar.status_show_battery = v;
                }
                if let Some(v) = payload.get("statusShowBatteryPct").and_then(Value::as_bool) {
                    c.bar.status_show_battery_pct = v;
                }
                if let Some(v) = payload.get("statusShowVolumePct").and_then(Value::as_bool) {
                    c.bar.status_show_volume_pct = v;
                }
                if let Some(v) = payload.get("notifHideWhenEmpty").and_then(Value::as_bool) {
                    c.bar.notif_hide_when_empty = v;
                }
                if let Some(v) = payload.get("notifShowBadge").and_then(Value::as_bool) {
                    c.bar.notif_show_badge = v;
                }
                if let Some(v) = payload.get("trayIconSize").and_then(Value::as_u64) {
                    c.bar.tray_icon_size = (v as u32).clamp(12, 24);
                }
                if let Some(v) = payload.get("kbAlwaysShow").and_then(Value::as_bool) {
                    c.bar.kb_always_show = v;
                }
                if let Some(arr) = payload.get("qsTiles").and_then(Value::as_array) {
                    let list: Vec<String> = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|s| s.to_string())
                        .collect();
                    if !list.is_empty() {
                        c.bar.qs_tiles = list;
                    }
                }
                if let Some(obj) = payload.get("qsTileSpans").and_then(Value::as_object) {
                    for (k, v) in obj {
                        if let Some(sp) = v.as_u64() {
                            c.bar.qs_tile_spans.insert(k.clone(), if sp <= 1 { 1 } else { 2 });
                        }
                    }
                }
                if let Some(v) = payload.get("morphDampingRatio").and_then(Value::as_f64) {
                    c.motion.morph_damping_ratio = v.clamp(0.35, 1.5);
                }
                if let Some(v) = payload.get("morphStiffness").and_then(Value::as_f64) {
                    c.motion.morph_stiffness = v.clamp(120.0, 900.0);
                }
                if let Some(v) = payload.get("popDampingRatio").and_then(Value::as_f64) {
                    c.motion.pop_damping_ratio = v.clamp(0.35, 1.5);
                }
                if let Some(v) = payload.get("popStiffness").and_then(Value::as_f64) {
                    c.motion.pop_stiffness = v.clamp(120.0, 900.0);
                }
                if payload.get("resetMotion").and_then(Value::as_bool).unwrap_or(false) {
                    c.motion = expressive_core::config::MotionConfig::default();
                }
                if let Some(v) = payload.get("nightLightEnabled").and_then(Value::as_bool) {
                    c.night_light.enabled = v;
                }
                if let Some(v) = payload.get("nightLightTemp").and_then(Value::as_u64) {
                    c.night_light.temperature_k = (v as u32).clamp(2000, 6500);
                }
                if let Some(v) = payload.get("screenshotDir").and_then(Value::as_str)
                    && !v.trim().is_empty()
                {
                    c.screenshots.dir = v.trim().to_string();
                }
                if let Some(v) = payload.get("screenshotFormat").and_then(Value::as_str)
                    && matches!(v, "png" | "jpg" | "webp")
                {
                    c.screenshots.format = v.to_string();
                }
                if let Some(v) = payload.get("screenshotCopyClipboard").and_then(Value::as_bool) {
                    c.screenshots.copy_to_clipboard = v;
                }
                if let Some(v) = payload.get("screenshotInstant").and_then(Value::as_bool) {
                    c.screenshots.instant_on_release = v;
                }
                if let Some(v) = payload.get("screenshotWindowSnap").and_then(Value::as_bool) {
                    c.screenshots.window_snap = v;
                }
                if let Some(v) = payload.get("screenshotDelaySec").and_then(Value::as_u64) {
                    c.screenshots.delay_sec = (v as u32).min(30);
                }
                if let Some(v) = payload.get("screenshotMoveKey").and_then(Value::as_str)
                    && (v == "shift" || v == "ctrl")
                {
                    c.screenshots.move_key = v.to_string();
                }
                if let Some(v) = payload.get("colorPickerFormat").and_then(Value::as_str)
                    && matches!(v, "hex" | "rgb" | "hsl")
                {
                    c.screenshots.color_picker_format = v.to_string();
                }
                if let Some(arr) = payload.get("recentColors").and_then(Value::as_array) {
                    let list: Vec<String> = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .filter(|s| s.starts_with('#') && (s.len() == 7 || s.len() == 4))
                        .take(6)
                        .map(|s| s.to_uppercase())
                        .collect();
                    c.screenshots.recent_colors = list;
                }
                if let Some(v) = payload.get("batteryWarnThreshold").and_then(Value::as_u64) {
                    c.power.battery_warn_threshold = (v as u32).clamp(5, 40);
                }
                let mut idle_dirty = false;
                if let Some(v) = payload.get("desktopWidgetsVisible").and_then(Value::as_bool) {
                    c.desktop.widgets_visible = v;
                }
                if let Some(arr) = payload.get("desktopWidgets").and_then(Value::as_array) {
                    let mut list = Vec::with_capacity(arr.len());
                    for item in arr {
                        let Some(obj) = item.as_object() else { continue; };
                        let uid = obj.get("uid").and_then(Value::as_str).unwrap_or("").trim().to_string();
                        let widget_type = obj.get("type").and_then(Value::as_str).unwrap_or("clock").trim().to_string();
                        if uid.is_empty() || widget_type.is_empty() {
                            continue;
                        }
                        let x = obj.get("x").and_then(Value::as_f64).unwrap_or(24.0).round() as i32;
                        let y = obj.get("y").and_then(Value::as_f64).unwrap_or(52.0).round() as i32;
                        list.push(expressive_core::config::DesktopWidgetItem {
                            uid,
                            widget_type,
                            x: x.max(0),
                            y: y.max(0),
                        });
                    }
                    c.desktop.widgets = list;
                }
                if let Some(v) = payload.get("idleLockSec").and_then(Value::as_u64) {
                    c.power.idle_lock_sec = v as u32;
                    idle_dirty = true;
                }
                if let Some(v) = payload.get("idleSuspendSec").and_then(Value::as_u64) {
                    c.power.idle_suspend_sec = v as u32;
                    idle_dirty = true;
                }
                if let Some(v) = payload.get("experimentalLock").and_then(Value::as_bool) {
                    c.power.experimental_lock = v;
                }
                if idle_dirty {
                    core.idle.apply(c.power.idle_lock_sec, c.power.idle_suspend_sec);
                }
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "plugin.setConfig" => {
            let plugin_id = payload.get("pluginId").and_then(Value::as_str).unwrap_or("");
            let instance_id = payload.get("instanceId").and_then(Value::as_str).unwrap_or("");
            let key = payload.get("key").and_then(Value::as_str).unwrap_or("");
            let scope = payload.get("scope").and_then(Value::as_str).unwrap_or("instance");
            if !key.is_empty() && plugins::is_valid_id(plugin_id) {
                if let Ok(mut c) = core.cfg.lock() {
                    let val = payload.get("value").cloned().unwrap_or(Value::Null);
                    let target = if scope == "global" || instance_id.is_empty() {
                        c.plugins.settings.entry(plugin_id.to_string()).or_default()
                    } else {
                        c.plugins.instances.entry(instance_id.to_string()).or_default()
                    };
                    if let Some(tv) = plugins::json_to_toml(&val) {
                        target.insert(key.to_string(), tv);
                    } else {
                        target.remove(key);
                    }
                    let _ = c.save();
                    core.sink.emit("config", &config_json(&c));
                }
            }
        }
        "plugin.refresh" => {
            if let Some(pid) = payload.get("pluginId").and_then(Value::as_str) {
                let sid = payload.get("slotId").and_then(Value::as_str);
                let _ = core.plugins.refresh(pid, sid);
            }
        }
        "plugin.reload" => {
            let snap_cfg = core.cfg.lock().ok().map(|c| c.clone());
            if let Some(c) = snap_cfg {
                if let Some(pid) = payload.get("pluginId").and_then(Value::as_str).filter(|s| !s.is_empty()) {
                    if let Ok(snap) = core.plugins.reload_one(pid, &c) {
                        core.sink.emit("plugins", &snap);
                        core.sink.emit("clearQmlCache", &json!({}));
                    }
                } else {
                    let snap = core.plugins.reload(&c);
                    core.sink.emit("plugins", &snap);
                    core.sink.emit("clearQmlCache", &json!({}));
                }
            }
        }
        "plugin.enable" => {
            if let Some(pid) = payload.get("pluginId").and_then(Value::as_str) {
                let snap_cfg = core.cfg.lock().ok().map(|mut c| {
                    if !c.plugins.enabled.iter().any(|x| x == pid) {
                        c.plugins.enabled.push(pid.to_string());
                        let _ = c.save();
                        core.sink.emit("config", &config_json(&c));
                    }
                    c.clone()
                });
                if let Some(c) = snap_cfg {
                    let snap = core.plugins.reload(&c);
                    core.sink.emit("plugins", &snap);
                }
            }
        }
        "plugin.disable" => {
            if let Some(pid) = payload.get("pluginId").and_then(Value::as_str) {
                let snap_cfg = core.cfg.lock().ok().map(|mut c| {
                    c.plugins.enabled.retain(|x| x != pid);
                    let _ = c.save();
                    core.sink.emit("config", &config_json(&c));
                    c.clone()
                });
                if let Some(c) = snap_cfg {
                    let snap = core.plugins.reload(&c);
                    core.sink.emit("plugins", &snap);
                }
            }
        }
        "plugin.run" => {
            if let Some(arr) = payload.get("args").and_then(Value::as_array) {
                let args: Vec<String> = arr
                    .iter()
                    .filter_map(Value::as_str)
                    .map(|s| s.to_string())
                    .collect();
                let pid = payload.get("pluginId").and_then(Value::as_str);
                let inst = payload.get("instanceId").and_then(Value::as_str);
                core.plugins.run_for_plugin(pid, inst, &args);
            }
        }
        "plugin.notify" => {
            let title = payload.get("title").and_then(Value::as_str).unwrap_or("Plugin").to_string();
            let body = payload.get("body").and_then(Value::as_str).unwrap_or("").to_string();
            let nh = Arc::clone(&core.notifications);
            h.spawn(async move {
                nh.push_local("expd", "dialog-information", &title, &body).await;
            });
        }
        "deps.refresh" => {
            core.sink.emit("deps", &deps_json(""));
        }
        "deps.install" => {
            let env = expressive_core::deps::detect_env();
            let Some(pm) = env.pm else {
                core.sink.emit(
                    "deps",
                    &expressive_core::deps::deps_json("", "", &env.unsupported_reason),
                );
                return;
            };
            if !env.has_pkexec {
                core.sink.emit(
                    "deps",
                    &expressive_core::deps::deps_json("", "", &env.unsupported_reason),
                );
                return;
            }
            let (primary, pkgs) = match expressive_core::deps::resolve_install_request(&payload, pm) {
                Ok(pair) => pair,
                Err(msg) => {
                    let err_dep = payload
                        .get("ids")
                        .and_then(Value::as_array)
                        .and_then(|a| a.first())
                        .and_then(Value::as_str)
                        .unwrap_or("");
                    core.sink.emit(
                        "deps",
                        &expressive_core::deps::deps_json("", err_dep, &msg),
                    );
                    return;
                }
            };
            let argv = pm.install_argv(&pkgs);
            let sink = core.sink;
            sink.emit("deps", &expressive_core::deps::deps_json(&primary, "", ""));
            h.spawn(async move {
                let mut cmd = tokio::process::Command::new("pkexec");
                cmd.args(&argv);
                cmd.stdout(std::process::Stdio::piped());
                cmd.stderr(std::process::Stdio::piped());
                match cmd.output().await {
                    Ok(out) if out.status.success() => {
                        sink.emit("deps", &expressive_core::deps::deps_json("", "", ""));
                    }
                    Ok(out) => {
                        let stderr = String::from_utf8_lossy(&out.stderr);
                        let stdout = String::from_utf8_lossy(&out.stdout);
                        let msg = expressive_core::deps::extract_install_error(
                            out.status.code(),
                            &stderr,
                            &stdout,
                        );
                        sink.emit("deps", &expressive_core::deps::deps_json("", &primary, &msg));
                    }
                    Err(err) => {
                        sink.emit(
                            "deps",
                            &expressive_core::deps::deps_json(
                                "",
                                &primary,
                                &format!("Failed to launch pkexec: {err}"),
                            ),
                        );
                    }
                }
            });
        }
        "nightlight.apply" => {
            let (enabled, temp) = if let Ok(mut c) = core.cfg.lock() {
                if let Some(v) = payload.get("enabled").and_then(Value::as_bool) {
                    c.night_light.enabled = v;
                }
                if let Some(v) = payload.get("temp").and_then(Value::as_u64) {
                    c.night_light.temperature_k = (v as u32).clamp(2000, 6500);
                }
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                (c.night_light.enabled, c.night_light.temperature_k)
            } else {
                (false, 4000)
            };
            core.nightlight.apply(enabled, temp);
        }
        "theme.regenerate" => {
            let cur = core.wallpaper.snapshot().current;
            let dark = core.dark_mode.load(Ordering::Relaxed);
            if !cur.is_empty() {
                core.wallpaper.apply_wallpaper(&cur, dark, true);
            }
        }
        "templates.list" => {
            let sink = core.sink.clone();
            let enabled = core
                .cfg
                .lock()
                .map(|c| c.appearance.enabled_templates.clone())
                .unwrap_or_default();
            h.spawn(async move {
                let items =
                    tokio::task::spawn_blocking(expressive_core::templates::list_available_templates)
                        .await
                        .unwrap_or_default();
                sink.emit(
                    "templates",
                    &json!({
                        "items": items,
                        "enabled": enabled,
                    }),
                );
            });
        }
        "templates.toggle" => {
            let id = payload
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
            if id.is_empty() {
                return;
            }
            let (enabled_list, turned_on) = if let Ok(mut c) = core.cfg.lock() {
                let turned_on = if let Some(pos) =
                    c.appearance.enabled_templates.iter().position(|x| x == &id)
                {
                    c.appearance.enabled_templates.remove(pos);
                    false
                } else {
                    c.appearance.enabled_templates.push(id.clone());
                    true
                };
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                (c.appearance.enabled_templates.clone(), turned_on)
            } else {
                (Vec::new(), false)
            };
            let dark = core.dark_mode.load(Ordering::Relaxed);
            let mode = if dark { "dark" } else { "light" };
            if turned_on {
                let one = vec![id];
                h.spawn(async move {
                    let _ = tokio::task::spawn_blocking(move || {
                        expressive_core::templates::apply_enabled_templates(&one, Some(mode));
                    })
                    .await;
                });
            } else {
                h.spawn(async move {
                    let _ = tokio::task::spawn_blocking(move || {
                        expressive_core::templates::run_template_undo(&id, mode);
                    })
                    .await;
                });
            }
            let _ = enabled_list;
        }
        "templates.apply" => {
            let enabled = core
                .cfg
                .lock()
                .map(|c| c.appearance.enabled_templates.clone())
                .unwrap_or_default();
            let dark = core.dark_mode.load(Ordering::Relaxed);
            let mode = if dark { "dark" } else { "light" };
            h.spawn(async move {
                let _ = tokio::task::spawn_blocking(move || {
                    expressive_core::templates::apply_enabled_templates(&enabled, Some(mode));
                })
                .await;
            });
        }

        // Compositor configuration (modular adapter; currently Umbriel)
        "compositor.read" => {
            let sink = core.sink.clone();
            h.spawn(async move {
                let state = tokio::task::spawn_blocking(
                    expressive_core::compositor_config::read_compositor_state,
                )
                .await
                .unwrap_or_else(|_| json!({ "ok": false, "available": false }));
                sink.emit("compositor", &state);
            });
        }
        "compositor.patch" => {
            let sink = core.sink.clone();
            let patch = payload.clone();
            h.spawn(async move {
                let res = tokio::task::spawn_blocking(move || {
                    expressive_core::compositor_config::apply_compositor_patch(&patch)
                })
                .await
                .unwrap_or_else(|_| json!({ "ok": false, "error": "Compositor config task failed" }));
                sink.emit("compositor", &res);
            });
        }
        "compositor.openConfig" => {
            if let Some(adapter) = expressive_core::compositor_config::active_adapter()
                && let Some(path) = adapter.config_path()
            {
                let _ = std::process::Command::new("xdg-open").arg(path).spawn();
            }
        }

        // Screen recording (wf-recorder)
        "capture.startRecord" => {
            if !has_bin("wf-recorder") {
                return;
            }
            let geometry = payload
                .get("geometry")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
            let raw_dir = payload
                .get("dir")
                .and_then(Value::as_str)
                .unwrap_or("~/Pictures/Screenshots")
                .to_string();
            let dir_path = if let Some(rest) = raw_dir.strip_prefix("~/")
                && let Some(home) = std::env::var_os("HOME")
            {
                PathBuf::from(home).join(rest)
            } else {
                PathBuf::from(raw_dir)
            };
            let _ = std::fs::create_dir_all(&dir_path);
            let stamp = chrono::Local::now().format("%Y-%m-%d_%H-%M-%S");
            let out_file = dir_path.join(format!("recording-{stamp}.mp4"));
            let out_str = out_file.to_string_lossy().to_string();
            let sink = core.sink;
            let nh = Arc::clone(&core.notifications);
            h.spawn(async move {
                let mut cmd = tokio::process::Command::new("wf-recorder");
                if !geometry.is_empty() {
                    cmd.args(["-g", &geometry]);
                }
                cmd.args(["-f", &out_str]);
                cmd.stdout(std::process::Stdio::null());
                cmd.stderr(std::process::Stdio::null());
                match cmd.spawn() {
                    Ok(mut child) => {
                        sink.emit("recording", &json!({ "active": true, "path": out_str }));
                        let _ = child.wait().await;
                        sink.emit("recording", &json!({ "active": false, "path": out_str }));
                        nh.push_local(
                            "Screen Recorder",
                            "media-record",
                            "Recording saved",
                            &out_str,
                        )
                        .await;
                    }
                    Err(e) => {
                        sink.emit("recording", &json!({ "active": false, "path": "" }));
                        nh.push_local(
                            "Screen Recorder",
                            "dialog-error",
                            "Recording failed",
                            &e.to_string(),
                        )
                        .await;
                    }
                }
            });
        }
        "capture.stopRecord" => {
            let _ = std::process::Command::new("pkill")
                .args(["-INT", "-x", "wf-recorder"])
                .status();
        }
        "polkit.submit" => {
            let pw = payload.get("password").and_then(Value::as_str).unwrap_or("");
            core.polkit.submit(pw);
        }
        "polkit.cancel" => {
            core.polkit.cancel();
        }
        "polkit.test" => {
            core.polkit.trigger_mock();
        }
        "clipboard.list" => {
            core.clipboard.emit_list();
        }
        "clipboard.copyText" => {
            if let Some(text) = payload.get("text").and_then(Value::as_str) {
                core.clipboard.copy_text(text);
            }
        }
        "clipboard.pick" => {
            if let Some(id) = payload.get("id").and_then(Value::as_str) {
                core.clipboard.pick(id);
            }
        }
        "clipboard.delete" => {
            if let Some(id) = payload.get("id").and_then(Value::as_str) {
                core.clipboard.delete(id);
            }
        }
        "clipboard.clear" => {
            core.clipboard.clear();
        }
        "emoji.search" => {
            let q = payload.get("query").and_then(Value::as_str).unwrap_or("");
            let cat = payload.get("category").and_then(Value::as_str).unwrap_or("all");
            let res = core.emoji.search(q, cat);
            if let Ok(v) = serde_json::to_value(res) {
                core.sink.emit("emoji", &v);
            }
        }
        "emoji.pick" => {
            if let Some(ch) = payload.get("ch").and_then(Value::as_str) {
                core.emoji.record_recent(ch);
                let q = payload.get("query").and_then(Value::as_str).unwrap_or("");
                let cat = payload.get("category").and_then(Value::as_str).unwrap_or("all");
                let res = core.emoji.search(q, cat);
                if let Ok(v) = serde_json::to_value(res) {
                    core.sink.emit("emoji", &v);
                }
            }
        }
        "capture.notify" => {
            let title = payload.get("title").and_then(Value::as_str).unwrap_or("Capture").to_string();
            let body = payload.get("body").and_then(Value::as_str).unwrap_or("").to_string();
            let nh = Arc::clone(&core.notifications);
            h.spawn(async move {
                nh.push_local("Expressive Capture", "camera-photo", &title, &body).await;
            });
        }
        "capture.setColorFormat" => {
            if let Some(fmt) = payload.get("format").and_then(Value::as_str)
                && matches!(fmt, "hex" | "rgb" | "hsl")
                && let Ok(mut c) = core.cfg.lock()
            {
                c.screenshots.color_picker_format = fmt.to_string();
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "qs.saveLayout" => {
            const KNOWN: [&str; 8] = [
                "wifi", "bluetooth", "mic", "theme", "dnd", "ppd", "audio", "visualizer",
            ];
            if let Ok(mut c) = core.cfg.lock() {
                if let Some(arr) = payload.get("tiles").and_then(Value::as_array) {
                    let mut next = Vec::new();
                    for item in arr {
                        if let Some(id) = item.as_str()
                            && KNOWN.contains(&id)
                            && !next.iter().any(|s: &String| s == id)
                        {
                            next.push(id.to_string());
                        }
                    }
                    if !next.is_empty() {
                        c.bar.qs_tiles = next;
                    }
                }
                if let Some(obj) = payload.get("spans").and_then(Value::as_object) {
                    for (k, v) in obj {
                        if KNOWN.contains(&k.as_str())
                            && let Some(sp) = v.as_u64()
                        {
                            c.bar
                                .qs_tile_spans
                                .insert(k.clone(), if sp <= 1 { 1 } else { 2 });
                        }
                    }
                }
                let _ = c.save();
                core.sink.emit("config", &config_json(&c));
                core.plugins.sync_runners(&c);
            }
        }
        "capture.addRecentColor" => {
            if let Some(raw) = payload.get("hex").and_then(Value::as_str) {
                let up = raw.trim().to_uppercase();
                if up.starts_with('#') && (up.len() == 7 || up.len() == 4)
                    && let Ok(mut c) = core.cfg.lock()
                {
                    let mut next = vec![up.clone()];
                    for existing in &c.screenshots.recent_colors {
                        let e = existing.to_uppercase();
                        if e != up && next.len() < 6 {
                            next.push(e);
                        }
                    }
                    c.screenshots.recent_colors = next;
                    let _ = c.save();
                    core.sink.emit("config", &config_json(&c));
                }
            }
        }

        // Wallpaper
        "wallpaper.refresh" => core.wallpaper.refresh_list(),
        "wallpaper.apply" => {
            if let Some(p) = payload.get("path").and_then(Value::as_str) {
                let dark = core.dark_mode.load(Ordering::Relaxed);
                core.wallpaper.apply_wallpaper(p, dark, true);
                if let Ok(mut c) = core.cfg.lock() {
                    c.wallpaper.current = p.to_string();
                    let _ = c.save();
                }
            }
        }
        "wallpaper.random" => {
            let dark = core.dark_mode.load(Ordering::Relaxed);
            core.wallpaper.random_next(dark);
            let cur = core.wallpaper.snapshot().current;
            if !cur.is_empty()
                && let Ok(mut c) = core.cfg.lock()
            {
                c.wallpaper.current = cur;
                let _ = c.save();
            }
        }
        "wallpaper.toggleAwww" => {
            core.wallpaper.toggle_awww();
            let use_awww = core.wallpaper.snapshot().use_awww;
            if let Ok(mut c) = core.cfg.lock() {
                c.wallpaper.use_awww = use_awww;
                let _ = c.save();
            }
        }
        "wallpaper.toggleAutoRotate" => {
            let rot = core.wallpaper.toggle_auto_rotate();
            if let Ok(mut c) = core.cfg.lock() {
                c.wallpaper.auto_rotate = rot;
                let _ = c.save();
            }
        }

        // Session (Qt/QML LockScreen.qml by default; optional experimental native ext-session-lock-v1)
        "session.lock" => {
            trigger_session_lock(core);
        }
        "lock.submit" => {
            if let Some(pw) = payload.get("password").and_then(Value::as_str) {
                core.lock.submit_password(pw.to_string());
            }
        }
        "lock.retryFprint" => {
            core.lock.retry_fprint();
        }
        "session.suspend" => {
            let was_locked = trigger_session_lock(core);
            h.spawn(async move {
                if !was_locked {
                    tokio::time::sleep(std::time::Duration::from_millis(400)).await;
                }
                let _ = logind::suspend_system().await;
            });
        }
        "session.reboot" => {
            h.spawn(async {
                let _ = logind::reboot_system().await;
            });
        }
        "session.poweroff" => {
            h.spawn(async {
                let _ = logind::poweroff_system().await;
            });
        }
        _ => {}
    }
}

/// Locks the session if not already locked.
/// Returns `true` if the session was already locked, `false` if a fresh lock was triggered.
fn trigger_session_lock_parts(
    cfg: &Arc<Mutex<ShellConfig>>,
    session_locking: &Arc<AtomicBool>,
    lock: &Arc<expressive_core::lock::LockHandle>,
) -> bool {
    let was_locked = lock.is_locked() || session_locking.load(Ordering::SeqCst);
    let use_experimental = cfg
        .lock()
        .map(|c| c.power.experimental_lock)
        .unwrap_or(false);
    if !use_experimental {
        lock.lock();
    } else if session_locking
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_ok()
    {
        let locking_flag = Arc::clone(session_locking);
        let fallback_lock = Arc::clone(lock);
        let spawned = std::thread::Builder::new()
            .name("session-lock".into())
            .spawn(move || {
                let ok = expressive_core::session_lock::run_ext_session_lock();
                locking_flag.store(false, Ordering::SeqCst);
                if !ok {
                    fallback_lock.lock();
                }
            });
        if spawned.is_err() {
            session_locking.store(false, Ordering::SeqCst);
            lock.lock();
        }
    }
    was_locked
}

fn trigger_session_lock(core: &EsCore) -> bool {
    trigger_session_lock_parts(&core.cfg, &core.session_locking, &core.lock)
}

#[unsafe(no_mangle)]
pub extern "C" fn es_core_get_image(
    core: *mut EsCore,
    key: *const c_char,
    out: *mut EsImageOut,
) -> c_int {
    if core.is_null() || key.is_null() || out.is_null() {
        return 1;
    }
    let core = unsafe { &*core };
    let key_str = parse_cstr(key);

    let found: Option<(i32, i32, Vec<u8>)> = if let Some(tray_key) = key_str.strip_prefix("tray/") {
        core.tray
            .items_rx
            .borrow()
            .iter()
            .find(|it| it.key == tray_key)
            .and_then(|it| it.pixmap.as_ref())
            .map(|p| (p.width, p.height, p.rgba.clone()))
    } else if let Some(id_s) = key_str.strip_prefix("notif/")
        && let Ok(id) = id_s.parse::<u32>()
    {
        core.notifications
            .history_rx
            .borrow()
            .iter()
            .find(|n| n.id == id)
            .and_then(|n| n.image_data.as_ref())
            .map(|img| (img.width, img.height, img.rgba.clone()))
    } else {
        None
    };

    if let Some((w, h, mut rgba)) = found {
        let len = rgba.len();
        rgba.shrink_to_fit();
        let ptr = rgba.as_mut_ptr();
        std::mem::forget(rgba);
        unsafe {
            (*out).rgba_ptr = ptr;
            (*out).rgba_len = len;
            (*out).width = w;
            (*out).height = h;
        }
        0
    } else {
        1
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_core_resolve_icon(
    core: *mut EsCore,
    app_id: *const c_char,
    out_buf: *mut c_char,
    out_len: usize,
) -> c_int {
    if core.is_null() || app_id.is_null() || out_buf.is_null() || out_len == 0 {
        return 1;
    }
    let core = unsafe { &*core };
    let id = parse_cstr(app_id);
    let icon = core
        .catalog
        .read()
        .ok()
        .and_then(|c| c.icon_for_app_id(&id));
    if let Some(icon) = icon {
        let bytes = icon.as_bytes();
        let n = bytes.len().min(out_len - 1);
        unsafe {
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_buf as *mut u8, n);
            *out_buf.add(n) = 0;
        }
        0
    } else {
        1
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_free_bytes(ptr: *mut u8, len: usize) {
    if !ptr.is_null() && len > 0 {
        unsafe {
            let _ = Vec::from_raw_parts(ptr, len, len);
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_capture_screen_png(path: *const c_char) -> i32 {
    if path.is_null() {
        return -1;
    }
    let Ok(p) = unsafe { CStr::from_ptr(path) }.to_str() else {
        return -1;
    };
    match expressive_core::screencopy::capture_screen_to_png(std::path::Path::new(p)) {
        Ok(()) => 0,
        Err(err) => {
            tracing::warn!("screencopy failed: {err:#}");
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn es_plugin_validate(
    path: *const c_char,
    out_buf: *mut c_char,
    out_len: usize,
) -> c_int {
    let p_str = parse_cstr(path);
    let (code, msg) = match plugins::validate_plugin_dir(std::path::Path::new(&p_str)) {
        Ok(m) => (0, m),
        Err(e) => (1, format!("err:{e}")),
    };
    if !out_buf.is_null() && out_len > 0 {
        let mut end = msg.len().min(out_len - 1);
        while end > 0 && !msg.is_char_boundary(end) {
            end -= 1;
        }
        unsafe {
            std::ptr::copy_nonoverlapping(msg.as_ptr(), out_buf as *mut u8, end);
            *out_buf.add(end) = 0;
        }
    }
    code
}

#[unsafe(no_mangle)]
pub extern "C" fn es_core_stop(core: *mut EsCore) {
    if !core.is_null() {
        let boxed = unsafe { Box::from_raw(core) };
        drop(boxed);
    }
}
