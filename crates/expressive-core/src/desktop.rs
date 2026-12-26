use notify::{Event, RecommendedWatcher, RecursiveMode, Watcher};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use tokio::sync::watch;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DesktopApp {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub exec: String,
    pub comment: String,
    pub generic_name: String,
    pub categories: Vec<String>,
    pub startup_wm_class: String,
    pub no_display: bool,
}

/// Fast in-memory XDG `.desktop` catalog + icon/name resolver matching `services/Umbriel.qml`.
#[derive(Debug, Default)]
pub struct AppCatalog {
    pub apps: Vec<DesktopApp>,
    by_id: HashMap<String, usize>,
    by_wm_class: HashMap<String, usize>,
    by_name: HashMap<String, usize>,
}

pub fn app_dirs() -> Vec<PathBuf> {
    let mut dirs_to_scan = Vec::new();
    if let Some(data_home) = dirs::data_dir() {
        dirs_to_scan.push(data_home.join("applications"));
        dirs_to_scan.push(data_home.join("flatpak/exports/share/applications"));
    }
    dirs_to_scan.push(PathBuf::from("/var/lib/flatpak/exports/share/applications"));
    dirs_to_scan.push(PathBuf::from("/usr/local/share/applications"));
    dirs_to_scan.push(PathBuf::from("/usr/share/applications"));
    dirs_to_scan
}

impl AppCatalog {
    pub fn scan() -> Self {
        let mut catalog = Self::default();
        for dir in app_dirs() {
            scan_dir(&dir, &mut catalog);
        }
        catalog
    }

    pub fn lookup(&self, app_id: &str) -> Option<&DesktopApp> {
        let raw = app_id.trim();
        if raw.is_empty() {
            return None;
        }
        let low = raw.to_lowercase();
        let stripped = low.strip_suffix(".desktop").unwrap_or(&low);

        if let Some(&idx) = self.by_id.get(stripped) {
            return self.apps.get(idx);
        }
        if let Some(&idx) = self.by_wm_class.get(stripped) {
            return self.apps.get(idx);
        }
        if let Some(&idx) = self.by_name.get(stripped) {
            return self.apps.get(idx);
        }
        // Last dot-segment fallback (e.g. `com.discord.libdiscord` -> `libdiscord`, `dev.zed.Zed` -> `zed`)
        if let Some(last) = stripped.rsplit('.').next() {
            if let Some(&idx) = self.by_id.get(last) {
                return self.apps.get(idx);
            }
            if let Some(&idx) = self.by_wm_class.get(last) {
                return self.apps.get(idx);
            }
            if let Some(&idx) = self.by_name.get(last) {
                return self.apps.get(idx);
            }
        }
        None
    }

    /// Resolve a FreeDesktop icon name or absolute file path for an Umbriel `app_id`,
    /// preserving the exact overrides from `services/Umbriel.qml`.
    pub fn icon_for_app_id(&self, app_id: &str) -> Option<String> {
        let raw = app_id.trim();
        if raw.is_empty() {
            return None;
        }
        let low = raw.to_lowercase();

        // Exact overrides from `services/Umbriel.qml`
        let override_icon = match low.as_str() {
            "com.discord.libdiscord" | "discord" => Some("discord"),
            "com.mitchellh.ghostty" => Some("com.mitchellh.ghostty"),
            "helium" => Some("helium-browser"),
            "dev.zed.zed" => Some("zed"),
            "md.obsidian.obsidian" => Some("obsidian"),
            "spotify" => Some("spotify-launcher"),
            "slick" => Some("slack"),
            "reaper" => Some("cockos-reaper"),
            "sunbird" => Some("thunderbird"),
            _ => None,
        };
        if let Some(ov) = override_icon {
            return Some(ov.to_string());
        }

        if let Some(app) = self.lookup(raw)
            && !app.icon.is_empty()
        {
            return Some(app.icon.clone());
        }

        // Direct fallback candidates
        if let Some(last) = low.rsplit('.').next()
            && !last.is_empty()
        {
            return Some(last.to_string());
        }
        Some(low)
    }

    pub fn display_name_for_app_id(&self, app_id: &str) -> String {
        let raw = app_id.trim();
        if raw.is_empty() {
            return String::new();
        }
        if let Some(app) = self.lookup(raw)
            && !app.name.is_empty()
        {
            return app.name.clone();
        }
        raw.rsplit('.').next().unwrap_or(raw).to_string()
    }
}

pub fn initial_for_name(name: &str) -> String {
    let clean = name.trim().trim_start_matches(|c: char| {
        c.is_whitespace() || matches!(c, '"' | '\'' | '(' | '[' | '.' | '_' | '-')
    });
    clean
        .chars()
        .next()
        .or_else(|| name.trim().chars().next())
        .map(|c| c.to_uppercase().to_string())
        .unwrap_or_else(|| "?".to_string())
}

fn scan_dir(dir: &Path, catalog: &mut AppCatalog) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().and_then(|e| e.to_str()) != Some("desktop") {
            continue;
        }
        let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let id_low = stem.to_lowercase();
        if catalog.by_id.contains_key(&id_low) {
            continue;
        }
        if let Some(app) = parse_desktop_file(&path, stem) {
            let idx = catalog.apps.len();
            catalog.by_id.insert(id_low, idx);
            if !app.startup_wm_class.is_empty() {
                catalog
                    .by_wm_class
                    .entry(app.startup_wm_class.to_lowercase())
                    .or_insert(idx);
            }
            if !app.name.is_empty() {
                catalog
                    .by_name
                    .entry(app.name.to_lowercase())
                    .or_insert(idx);
            }
            catalog.apps.push(app);
        }
    }
}

fn parse_desktop_file(path: &Path, id: &str) -> Option<DesktopApp> {
    let content = std::fs::read_to_string(path).ok()?;
    let mut in_entry = false;
    let mut name = String::new();
    let mut icon = String::new();
    let mut exec = String::new();
    let mut comment = String::new();
    let mut generic_name = String::new();
    let mut categories = Vec::new();
    let mut startup_wm_class = String::new();
    let mut no_display = false;
    let mut entry_type = String::new();

    for line in content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            in_entry = trimmed == "[Desktop Entry]";
            continue;
        }
        if !in_entry {
            continue;
        }
        let Some((k, v)) = trimmed.split_once('=') else {
            continue;
        };
        let k = k.trim();
        let v = v.trim();
        match k {
            "Type" => entry_type = v.to_string(),
            "Name" if name.is_empty() => name = v.to_string(),
            "Icon" if icon.is_empty() => icon = v.to_string(),
            "Exec" if exec.is_empty() => exec = v.to_string(),
            "Comment" if comment.is_empty() => comment = v.to_string(),
            "GenericName" if generic_name.is_empty() => generic_name = v.to_string(),
            "StartupWMClass" if startup_wm_class.is_empty() => startup_wm_class = v.to_string(),
            "Categories" if categories.is_empty() => {
                categories = v
                    .split(';')
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string())
                    .collect();
            }
            "NoDisplay" | "Hidden" if v.eq_ignore_ascii_case("true") => no_display = true,
            _ => {}
        }
    }

    if entry_type != "Application" || name.is_empty() {
        return None;
    }

    Some(DesktopApp {
        id: id.to_string(),
        name,
        icon,
        exec,
        comment,
        generic_name,
        categories,
        startup_wm_class,
        no_display,
    })
}

/// Split a desktop `Exec=` string into argv tokens, stripping XDG field codes (`%u`, `%U`, `%f`, `%F`, etc.)
/// and optionally inserting dropped file paths.
pub fn parse_exec_argv(exec: &str, files: &[String]) -> Vec<String> {
    let mut raw_tokens = Vec::new();
    let mut cur = String::new();
    let mut in_single = false;
    let mut in_double = false;
    let mut escape = false;

    for ch in exec.chars() {
        if escape {
            cur.push(ch);
            escape = false;
            continue;
        }
        match ch {
            '\\' if !in_single => escape = true,
            '\'' if !in_double => in_single = !in_single,
            '"' if !in_single => in_double = !in_double,
            c if c.is_whitespace() && !in_single && !in_double => {
                if !cur.is_empty() {
                    raw_tokens.push(std::mem::take(&mut cur));
                }
            }
            _ => cur.push(ch),
        }
    }
    if !cur.is_empty() {
        raw_tokens.push(cur);
    }

    let mut out = Vec::new();
    let mut inserted_files = false;
    for tok in raw_tokens {
        match tok.as_str() {
            "%f" | "%u" => {
                if let Some(first) = files.first() {
                    out.push(first.clone());
                    inserted_files = true;
                }
            }
            "%F" | "%U" => {
                for f in files {
                    out.push(f.clone());
                }
                if !files.is_empty() {
                    inserted_files = true;
                }
            }
            "%i" | "%c" | "%k" | "%d" | "%D" | "%n" | "%N" | "%v" | "%m" => {}
            other => {
                if other.contains('%') {
                    let cleaned = other
                        .replace("%%", "%")
                        .replace("%u", "")
                        .replace("%U", "")
                        .replace("%f", "")
                        .replace("%F", "");
                    if !cleaned.is_empty() {
                        out.push(cleaned);
                    }
                } else {
                    out.push(other.to_string());
                }
            }
        }
    }
    if !inserted_files && !files.is_empty() {
        for f in files {
            out.push(f.clone());
        }
    }
    out
}

/// Launch a `.desktop` application cleanly inside its own transient systemd user scope
/// (with detached fallback) so launched apps never live inside the shell's cgroup.
pub fn launch_desktop_app(app: &DesktopApp, files: &[String]) {
    let argv = parse_exec_argv(&app.exec, files);
    if argv.is_empty() {
        return;
    }
    let ts_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let unit = format!(
        "expressive-app-{}-{}",
        app.id
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
            .collect::<String>(),
        ts_ms
    );
    let spawned = std::process::Command::new("systemd-run")
        .args(["--user", "--scope", "--unit", &unit, "--"])
        .args(&argv)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
    match spawned {
        Ok(mut child) => {
            let started = std::time::Instant::now();
            std::thread::spawn(move || {
                if let Ok(status) = child.wait() {
                    if !status.success() && started.elapsed() < std::time::Duration::from_millis(250)
                    {
                        let _ = std::process::Command::new(&argv[0])
                            .args(&argv[1..])
                            .stdin(std::process::Stdio::null())
                            .stdout(std::process::Stdio::null())
                            .stderr(std::process::Stdio::null())
                            .spawn();
                    }
                }
            });
        }
        Err(_) => {
            let _ = std::process::Command::new(&argv[0])
                .args(&argv[1..])
                .stdin(std::process::Stdio::null())
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn();
        }
    }
}

pub fn launch_shell_command(cmd: &str) {
    let _ = std::process::Command::new("sh")
        .args(["-c", cmd])
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
}

pub fn launch_in_terminal(cmd: &str) {
    let wrapped = format!("{cmd}; echo; read -p 'Press Enter to close...' _");
    for term in [
        "ghostty",
        "foot",
        "kitty",
        "alacritty",
        "wezterm",
        "konsole",
        "gnome-terminal",
    ] {
        if std::process::Command::new(term)
            .args(["-e", "sh", "-c", &wrapped])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn()
            .is_ok()
        {
            return;
        }
    }
}

pub fn open_url(url: &str) {
    let _ = std::process::Command::new("xdg-open")
        .arg(url)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
}

/// Watches XDG `.desktop` directories via `inotify` and broadcasts updated catalogs
/// whenever apps are installed, removed, or modified.
pub fn spawn_app_watcher() -> watch::Receiver<Arc<AppCatalog>> {
    // Start empty so startup doesn't block on scanning every `.desktop` file before QML loads.
    let (tx, rx) = watch::channel(Arc::new(AppCatalog::default()));

    std::thread::Builder::new()
        .name("desktop-watch".into())
        .spawn(move || {
            let initial = Arc::new(AppCatalog::scan());
            let mut last_apps = initial.apps.clone();
            let _ = tx.send(initial);

            let (ev_tx, ev_rx) = std::sync::mpsc::channel::<notify::Result<Event>>();
            let Ok(mut watcher) = RecommendedWatcher::new(ev_tx, notify::Config::default()) else {
                tracing::warn!("Could not initialize inotify watcher for .desktop directories");
                return;
            };
            let target_dirs = app_dirs();
            let mut watched = HashSet::new();
            let sync_watches = |w: &mut RecommendedWatcher, seen: &mut HashSet<PathBuf>| {
                for dir in &target_dirs {
                    if !seen.contains(dir) && dir.is_dir() {
                        if let Err(err) = w.watch(dir, RecursiveMode::NonRecursive) {
                            tracing::debug!("Could not watch {}: {err}", dir.display());
                        } else {
                            seen.insert(dir.clone());
                        }
                    }
                }
            };
            sync_watches(&mut watcher, &mut watched);
            if watched.is_empty() {
                tracing::warn!("No XDG applications directories found to watch");
                return;
            }

            while let Ok(res) = ev_rx.recv() {
                let Ok(event) = res else { continue };
                let relevant = matches!(
                    event.kind,
                    notify::EventKind::Create(_)
                        | notify::EventKind::Modify(_)
                        | notify::EventKind::Remove(_)
                );
                if !relevant {
                    continue;
                }
                let touches_desktop = event
                    .paths
                    .iter()
                    .any(|p| p.extension().is_some_and(|e| e == "desktop"));
                if !touches_desktop {
                    continue;
                }
                // Debounce bursts from package managers installing/updating multiple files
                std::thread::sleep(std::time::Duration::from_millis(250));
                while ev_rx.try_recv().is_ok() {}
                sync_watches(&mut watcher, &mut watched);

                let next = Arc::new(AppCatalog::scan());
                if next.apps != last_apps {
                    last_apps = next.apps.clone();
                    if tx.send(next).is_err() {
                        break;
                    }
                }
            }
        })
        .ok();

    rx
}
