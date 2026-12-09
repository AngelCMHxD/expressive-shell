#!/usr/bin/env python3
"""Generate Material 3 Expressive palettes from a wallpaper via matugen v4
and render Noctalia-compatible app templates from ~/.config/quickshell/templates/."""
import colorsys
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

CONFIG = Path.home() / ".config"
QS_DIR = CONFIG / "quickshell"
GB_CONFIG_DIR = CONFIG / "expressive-shell"
QS_COLORS = GB_CONFIG_DIR / "colors.json"
QS_TEMPLATE_ROOTS = [
    Path.home() / ".local" / "state" / "expressive-shell" / "templates",
    GB_CONFIG_DIR / "templates",
]
UMBRIEL_COLORS = CONFIG / "umbriel" / "expressive-colors.toml"

PLACEHOLDER_RE = re.compile(r"\{\{\s*([a-zA-Z0-9_.\-| ]+?)\s*\}\}")


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".tmp-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def get_hex(colors: dict, key: str, mode: str, fallback: str) -> str:
    entry = colors.get(key)
    if isinstance(entry, dict):
        sub = entry.get(mode) or entry.get("default")
        if isinstance(sub, dict) and sub.get("color"):
            return sub["color"]
        if isinstance(sub, str):
            return sub
    return fallback


def build_palette(colors: dict, mode: str) -> dict:
    fb = {
        "dark": ("#80d5c4", "#00372f", "#005045", "#9cf2e0", "#0e1513", "#1a211f", "#dee4e1", "#bec9c5", "#3f4946"),
        "light": ("#006b5d", "#ffffff", "#9cf2e0", "#00201b", "#f5fbf8", "#e9efec", "#171d1b", "#3f4946", "#bec9c5"),
    }[mode]
    keys = [
        ("primary", fb[0]),
        ("on_primary", fb[1]),
        ("primary_container", fb[2]),
        ("on_primary_container", fb[3]),
        ("secondary", fb[0]),
        ("on_secondary", fb[1]),
        ("secondary_container", fb[2]),
        ("on_secondary_container", fb[3]),
        ("tertiary", fb[0]),
        ("on_tertiary", fb[1]),
        ("tertiary_container", fb[2]),
        ("on_tertiary_container", fb[3]),
        ("surface", fb[4]),
        ("surface_dim", fb[4]),
        ("surface_bright", fb[5]),
        ("surface_container_lowest", fb[4]),
        ("surface_container_low", fb[5]),
        ("surface_container", fb[5]),
        ("surface_container_high", fb[5]),
        ("surface_container_highest", fb[5]),
        ("on_surface", fb[6]),
        ("on_surface_variant", fb[7]),
        ("outline", fb[7]),
        ("outline_variant", fb[8]),
        ("inverse_surface", fb[6]),
        ("inverse_on_surface", fb[4]),
        ("inverse_primary", fb[2]),
        ("background", fb[4]),
        ("on_background", fb[6]),
        ("shadow", "#000000"),
        ("scrim", "#000000"),
        ("error", "#ffb4ab" if mode == "dark" else "#ba1a1a"),
        ("on_error", "#690005" if mode == "dark" else "#ffffff"),
        ("error_container", "#93000a" if mode == "dark" else "#ffdad6"),
        ("on_error_container", "#ffdad6" if mode == "dark" else "#410002"),
    ]
    out = {}
    # Include every role matugen v4 emits natively (surface_variant, *_fixed, source_color, etc.)
    for k, entry in colors.items():
        if isinstance(entry, dict):
            sub = entry.get(mode) or entry.get("default")
            if isinstance(sub, dict) and sub.get("color"):
                out[k] = sub["color"]
            elif isinstance(sub, str):
                out[k] = sub

    # Ensure core roles always have safe fallbacks
    for k, default in keys:
        out.setdefault(k, get_hex(colors, k, mode, default))

    # Noctalia extra color aliases (used by umbriel, terminals, community templates)
    out.setdefault("surface_variant", out["surface_container_highest"])
    out.setdefault("terminal_background", out["surface_container_lowest"])
    out.setdefault("terminal_foreground", out["on_surface"])
    out.setdefault("terminal_cursor", out["primary"])
    out.setdefault("terminal_selection_background", out["primary_container"])
    out.setdefault("terminal_selection_foreground", out["on_primary_container"])
    out.setdefault("surface_tint", out["primary"])
    out.setdefault("hover", out["tertiary"])
    out.setdefault("on_hover", out["on_tertiary"])
    out.setdefault("terminal_cursor_text", out["on_primary"])
    out.setdefault("terminal_selection_bg", out["primary_container"])
    out.setdefault("terminal_selection_fg", out["on_primary_container"])
    out.setdefault("terminal_selection_background", out["primary_container"])
    out.setdefault("terminal_selection_foreground", out["on_primary_container"])
    out["live_pill"] = "#4cd964" if mode == "dark" else "#5be078"
    out["on_live_pill"] = "#002108"

    # Noctalia-compatible ANSI 16-color terminal palette harmonized toward the wallpaper's primary hue
    def harmonize(base_hex: str, target_hex: str, mix: float = 0.22, lift: float = 0.0) -> str:
        br, bg, bb = [c / 255.0 for c in hex_to_rgb(base_hex)]
        tr, tg, tb = [c / 255.0 for c in hex_to_rgb(target_hex)]
        r = br * (1.0 - mix) + tr * mix
        g = bg * (1.0 - mix) + tg * mix
        b = bb * (1.0 - mix) + tb * mix
        h, l, s = colorsys.rgb_to_hls(r, g, b)
        l = max(0.05, min(0.95, l + lift))
        rr, gg, bb2 = colorsys.hls_to_rgb(h, l, s)
        return f"#{int(round(rr * 255)):02x}{int(round(gg * 255)):02x}{int(round(bb2 * 255)):02x}"

    prim = out["primary"]
    if mode == "dark":
        ansi = {
            "terminal_normal_black": out["surface_container_lowest"],
            "terminal_bright_black": out["outline"],
            "terminal_normal_red": out["error"],
            "terminal_bright_red": harmonize(out["error"], prim, 0.14, 0.08),
            "terminal_normal_green": harmonize("#8bd589", prim, 0.22),
            "terminal_bright_green": harmonize("#8bd589", prim, 0.22, 0.10),
            "terminal_normal_yellow": out["tertiary"],
            "terminal_bright_yellow": harmonize(out["tertiary"], prim, 0.15, 0.10),
            "terminal_normal_blue": prim,
            "terminal_bright_blue": harmonize(prim, "#ffffff", 0.20, 0.06),
            "terminal_normal_magenta": out["secondary"],
            "terminal_bright_magenta": harmonize(out["secondary"], prim, 0.18, 0.10),
            "terminal_normal_cyan": harmonize("#7fd4c8", prim, 0.24),
            "terminal_bright_cyan": harmonize("#7fd4c8", prim, 0.24, 0.10),
            "terminal_normal_white": out["on_surface_variant"],
            "terminal_bright_white": out["on_surface"],
        }
    else:
        ansi = {
            "terminal_normal_black": out["on_surface"],
            "terminal_bright_black": out["outline"],
            "terminal_normal_red": out["error"],
            "terminal_bright_red": harmonize(out["error"], prim, 0.14, -0.06),
            "terminal_normal_green": harmonize("#3d8f40", prim, 0.20),
            "terminal_bright_green": harmonize("#3d8f40", prim, 0.20, -0.08),
            "terminal_normal_yellow": out["tertiary"],
            "terminal_bright_yellow": harmonize(out["tertiary"], prim, 0.15, -0.08),
            "terminal_normal_blue": prim,
            "terminal_bright_blue": harmonize(prim, "#000000", 0.14, -0.06),
            "terminal_normal_magenta": out["secondary"],
            "terminal_bright_magenta": harmonize(out["secondary"], prim, 0.18, -0.08),
            "terminal_normal_cyan": harmonize("#1f7f85", prim, 0.22),
            "terminal_bright_cyan": harmonize("#1f7f85", prim, 0.22, -0.08),
            "terminal_normal_white": out["surface_container_high"],
            "terminal_bright_white": out["surface"],
        }
    for k, v in ansi.items():
        out.setdefault(k, v)
    return out


def hex_to_rgb(hex_color: str) -> tuple[int, int, int]:
    h = hex_color.lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    if len(h) < 6:
        return (0, 0, 0)
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def format_color_prop(hex_color: str, prop: str) -> str:
    h = hex_color if hex_color.startswith("#") else "#" + hex_color
    stripped = h.lstrip("#")
    r, g, b = hex_to_rgb(h)
    if prop == "hex":
        return h
    if prop == "hex_stripped":
        return stripped
    if prop == "rgb":
        return f"rgb({r}, {g}, {b})"
    if prop == "rgb_csv":
        return f"{r}, {g}, {b}"
    if prop == "rgba":
        return f"rgba({r}, {g}, {b}, 1.0)"
    if prop == "red":
        return str(r)
    if prop == "green":
        return str(g)
    if prop == "blue":
        return str(b)
    if prop in ("hue", "saturation", "lightness"):
        h_val, l_val, s_val = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        if prop == "hue":
            return str(round(h_val * 360))
        if prop == "saturation":
            return str(round(s_val * 100))
        return str(round(l_val * 100))
    return h


def apply_color_filter(hex_color: str, filter_expr: str) -> str:
    tokens = filter_expr.strip().split()
    if not tokens:
        return hex_color
    op = tokens[0].lower()
    arg = float(tokens[1]) if len(tokens) > 1 else 0.0
    r, g, b = [c / 255.0 for c in hex_to_rgb(hex_color)]
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    # Handle both 0..100 percentages (e.g. `lighten 10` or `lighten 1`) and 0..1 fractions
    delta = arg / 100.0 if abs(arg) >= 1.0 else arg
    if op == "lighten":
        l = min(1.0, l + delta)
    elif op == "darken":
        l = max(0.0, l - delta)
    elif op == "saturate":
        s = min(1.0, s + delta)
    elif op == "desaturate":
        s = max(0.0, s - delta)
    else:
        return hex_color
    rr, gg, bb = colorsys.hls_to_rgb(h, l, s)
    return f"#{int(round(rr * 255)):02x}{int(round(gg * 255)):02x}{int(round(bb * 255)):02x}"


def apply_string_filters(val: str, filters: list[str]) -> str:
    res = val
    for f in filters:
        fl = f.lower().strip()
        if fl == "upper":
            res = res.upper()
        elif fl == "lower":
            res = res.lower()
        elif fl == "strip_hash":
            res = res.lstrip("#")
        elif fl.startswith("replace:"):
            rest = f[f.index(":") + 1 :]
            m = re.match(r'^\s*"([^"]*)"\s*,\s*"([^"]*)"\s*$', rest)
            if not m:
                m = re.match(r"^\s*'([^']*)'\s*,\s*'([^']*)'\s*$", rest)
            if m:
                res = res.replace(m.group(1), m.group(2))
    return res


def render_noctalia_template(text: str, palettes: dict, mode: str, image: str, config_dir: Path) -> str:
    """Render Noctalia / matugen `{{colors.<role>.<variant>.<format> | filter arg}}` placeholders."""
    def repl(match: re.Match) -> str:
        raw_expr = match.group(1)
        pipe_parts = [p.strip() for p in raw_expr.split("|")]
        expr = pipe_parts[0]
        filters = pipe_parts[1:]

        if expr == "image":
            return apply_string_filters(image, filters)
        if expr == "mode":
            return apply_string_filters(mode, filters)
        if expr == "config_dir":
            return apply_string_filters(str(config_dir), filters)

        parts = expr.split(".")
        if parts[0] == "colors" and len(parts) >= 2:
            role = parts[1]
            variant = mode
            fmt = "hex"
            if len(parts) == 3:
                if parts[2] in ("dark", "light", "default"):
                    variant = mode if parts[2] == "default" else parts[2]
                else:
                    fmt = parts[2]
            elif len(parts) >= 4:
                variant = mode if parts[2] == "default" else parts[2]
                fmt = parts[3]

            pal = palettes.get(variant, palettes[mode])
            color = pal.get(role)
            if color:
                for f in filters:
                    if f.lower() in ("upper", "lower", "strip_hash"):
                        continue
                    try:
                        color = apply_color_filter(color, f)
                    except Exception:
                        pass
                res = format_color_prop(color, fmt)
                return apply_string_filters(res, filters)
        return match.group(0)

    return PLACEHOLDER_RE.sub(repl, text)


def expand_template_path(raw: str, base_dir: Path) -> Path:
    home = Path.home()
    xdg_map = {
        "XDG_CONFIG_HOME": os.environ.get("XDG_CONFIG_HOME") or str(CONFIG),
        "XDG_DATA_HOME": os.environ.get("XDG_DATA_HOME") or str(home / ".local" / "share"),
        "XDG_CACHE_HOME": os.environ.get("XDG_CACHE_HOME") or str(home / ".cache"),
        "XDG_STATE_HOME": os.environ.get("XDG_STATE_HOME") or str(home / ".local" / "state"),
    }
    s = raw.replace("{{ config_dir }}", str(base_dir)).replace("{{config_dir}}", str(base_dir))
    for k, v in xdg_map.items():
        s = s.replace(f"${k}", v).replace(f"${{{k}}}", v)
    s = os.path.expandvars(os.path.expanduser(s))
    p = Path(s)
    if not p.is_absolute():
        p = (base_dir / p).resolve()
    return p


def expand_hook_cmd(cmd: str, base_dir: Path, mode: str = "dark") -> str:
    return (
        str(cmd)
        .replace("{{ config_dir }}", str(base_dir))
        .replace("{{config_dir}}", str(base_dir))
        .replace("{{ mode }}", mode)
        .replace("{{mode}}", mode)
    )


def run_dynamic_cmd(cmd: str, base_dir: Path, mode: str = "dark") -> str:
    expanded = expand_hook_cmd(cmd, base_dir, mode)
    proc = subprocess.run(expanded, shell=True, cwd=str(base_dir), capture_output=True, text=True, check=False)
    return proc.stdout.strip() if proc.returncode == 0 else ""


def load_enabled_templates() -> set[str]:
    state_path = GB_CONFIG_DIR / "settings.json"
    if not state_path.is_file():
        return set()
    try:
        data = json.loads(state_path.read_text(encoding="utf-8"))
        enabled = data.get("enabledTemplates")
        if isinstance(enabled, list):
            return {str(x) for x in enabled}
    except Exception:
        pass
    return set()


def find_template_manifests() -> list[Path]:
    manifests: list[Path] = []
    seen: set[Path] = set()
    valid_names = {"builtin.toml", "templates.toml", "template.toml"}
    for root in QS_TEMPLATE_ROOTS:
        if not root.is_dir():
            continue
        for p in sorted(root.rglob("*.toml")):
            if p.name not in valid_names:
                continue
            try:
                rel_depth = len(p.relative_to(root).parts)
            except ValueError:
                continue
            if rel_depth <= 3 and p not in seen:
                seen.add(p)
                manifests.append(p)
    return manifests


def process_noctalia_templates(palettes: dict, mode: str, image: str) -> None:
    enabled_set = load_enabled_templates()
    if not enabled_set:
        return

    for manifest in find_template_manifests():
        base_dir = manifest.parent
        try:
            doc = tomllib.loads(manifest.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"apply-theme: failed parsing {manifest}: {exc}", file=sys.stderr)
            continue

        catalog = doc.get("catalog") if isinstance(doc.get("catalog"), dict) else {}
        templates = doc.get("templates")
        if not isinstance(templates, dict):
            continue

        # Community templates define a single [catalog.<id>] covering all [templates.*] in that file;
        # builtin.toml defines multiple [catalog.<id>] matching [templates.<id>].
        single_cat_id = next(iter(catalog.keys())) if len(catalog) == 1 else None

        for name, cfg in templates.items():
            if not isinstance(cfg, dict) or cfg.get("enabled", True) is False:
                continue

            cat_id = name if name in catalog else (single_cat_id or name)
            if name not in enabled_set and cat_id not in enabled_set:
                continue

            req_raw = cfg.get("requires_path")
            if req_raw and not expand_template_path(str(req_raw), base_dir).exists():
                continue

            in_raw = cfg.get("input_path")
            if not in_raw and isinstance(cfg.get("input_path_modes"), dict):
                in_raw = cfg["input_path_modes"].get(mode) or cfg["input_path_modes"].get("dark")
            if not in_raw and cfg.get("input_path_dynamic"):
                in_raw = run_dynamic_cmd(str(cfg["input_path_dynamic"]), base_dir, mode)
            if not in_raw:
                continue

            in_path = expand_template_path(str(in_raw), base_dir)
            if not in_path.is_file():
                continue

            pre_hook = cfg.get("pre_hook")
            if pre_hook:
                try:
                    pre_cmd = expand_hook_cmd(str(pre_hook), base_dir, mode)
                    subprocess.run(pre_cmd, shell=True, cwd=str(base_dir), capture_output=True, check=False)
                except Exception as e:
                    print(f"template {name}: pre_hook error ({e})", file=sys.stderr)

            out_raw = cfg.get("output_path")
            if not out_raw and isinstance(cfg.get("output_path_modes"), dict):
                out_raw = cfg["output_path_modes"].get(mode) or cfg["output_path_modes"].get("dark")
            if not out_raw and cfg.get("output_path_dynamic"):
                dyn_out = run_dynamic_cmd(str(cfg["output_path_dynamic"]), base_dir, mode)
                out_raw = [line.strip() for line in dyn_out.splitlines() if line.strip()]
            if not out_raw:
                continue

            out_list = out_raw if isinstance(out_raw, list) else [out_raw]
            rendered = render_noctalia_template(
                in_path.read_text(encoding="utf-8"),
                palettes,
                mode,
                image,
                base_dir,
            )

            # For multi-client bundles (like Discord), only write to clients whose config dir exists
            # so we don't spam empty folders for uninstalled clients.
            multi_bundle = single_cat_id is not None and len(templates) > 3
            wrote_any = False
            for out_entry in out_list:
                out_path = expand_template_path(str(out_entry), base_dir)
                if multi_bundle and not out_path.parent.exists() and not out_path.parent.parent.exists():
                    continue
                try:
                    atomic_write(out_path, rendered)
                    wrote_any = True
                except PermissionError:
                    # If the file already exists and is writable by us (parent dir is root-owned), write directly
                    try:
                        out_path.write_text(rendered, encoding="utf-8")
                        wrote_any = True
                    except PermissionError:
                        # One-time pkexec to create & chown the target file to current user so future runs need no prompt
                        uid, gid = os.getuid(), os.getgid()
                        res = subprocess.run(
                            [
                                "pkexec", "sh", "-c",
                                'mkdir -p "$(dirname "$1")" && touch "$1" && chown "$2:$3" "$1"',
                                "_", str(out_path), str(uid), str(gid),
                            ],
                            capture_output=True,
                            check=False,
                        )
                        if res.returncode == 0:
                            out_path.write_text(rendered, encoding="utf-8")
                            wrote_any = True
                        else:
                            print(f"template {name}: skipped {out_path} (pkexec declined/failed)", file=sys.stderr)
                except OSError as e:
                    print(f"template {name}: skipped {out_path} ({e})", file=sys.stderr)

            post_hook = cfg.get("post_hook")
            if post_hook and wrote_any:
                try:
                    cmd = expand_hook_cmd(str(post_hook), base_dir, mode)
                    if cfg.get("hook_async"):
                        subprocess.Popen(cmd, shell=True, cwd=str(base_dir), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                    else:
                        subprocess.run(cmd, shell=True, cwd=str(base_dir), capture_output=True, check=False)
                except Exception as e:
                    print(f"template {name}: post_hook error ({e})", file=sys.stderr)


def build_umbriel_toml(p: dict) -> str:
    def h(k: str, alpha: str = "FF") -> str:
        return p[k].upper() + alpha

    return f"""# Auto-generated by Expressive Quickshell (matugen)
[colors]
background = "{h('surface_container')}"
text_primary = "{h('on_surface')}"
text_muted = "{h('on_surface_variant')}"
accent_primary = "{h('primary')}"
accent_secondary = "{h('secondary')}"
warning = "{h('tertiary')}"
error = "{h('error')}"
insert_hint = "{h('tertiary', '80')}"
backdrop = "{h('surface_container_highest')}"

[colors.border]
focused = "{h('primary')}"
unfocused = "{h('outline_variant')}"
outer = "{h('surface_container_lowest')}"

[colors.overview]
background_tint = "{h('surface_container_lowest', '88')}"
badge = "{h('primary')}"
workspace_background = "{h('surface_container_lowest')}"

[colors.tab_bar]
background = "{h('surface_container')}"
text = "{h('on_surface_variant')}"
active = "{h('primary')}"
active_text = "{h('on_primary')}"
active_unfocused = "{h('surface_container_highest')}"
active_unfocused_text = "{h('on_surface')}"
urgent = "{h('error')}"
urgent_text = "{h('on_error')}"

[colors.title_bar]
background = "{h('surface_container')}"
background_unfocused = "{h('surface_container_lowest')}"
text = "{h('on_surface')}"
text_unfocused = "{h('on_surface_variant')}"
close = "{h('error')}"
close_glyph = "{h('on_error')}"
close_glyph_hover = "{h('on_error')}"
maximize = "{h('primary')}"
maximize_glyph = "{h('on_primary')}"
maximize_glyph_hover = "{h('on_primary')}"
minimize = "{h('secondary')}"
minimize_glyph = "{h('on_secondary')}"
minimize_glyph_hover = "{h('on_secondary')}"

[[window_rule]]
match.is_scratchpad = true
border_color_focused = "{h('tertiary')}"
border_color_unfocused = "{h('tertiary_container')}"
"""


VALID_SCHEMES = {
    "scheme-tonal-spot",
    "scheme-expressive",
    "scheme-vibrant",
    "scheme-fidelity",
    "scheme-content",
    "scheme-fruit-salad",
    "scheme-rainbow",
    "scheme-neutral",
    "scheme-monochrome",
}


def load_matugen_scheme() -> str:
    state_path = GB_CONFIG_DIR / "settings.json"
    if state_path.is_file():
        try:
            data = json.loads(state_path.read_text(encoding="utf-8"))
            scheme = str(data.get("matugenScheme") or "")
            if scheme in VALID_SCHEMES:
                return scheme
        except Exception:
            pass
    return "scheme-tonal-spot"


def run_template_undo(target_id: str) -> None:
    for manifest in find_template_manifests():
        try:
            doc = tomllib.loads(manifest.read_text(encoding="utf-8"))
        except Exception:
            continue
        templates = doc.get("templates")
        if not isinstance(templates, dict):
            continue
        base_dir = manifest.parent
        catalog = doc.get("catalog") if isinstance(doc.get("catalog"), dict) else {}
        single_cat_id = next(iter(catalog.keys())) if len(catalog) == 1 else None

        for name, cfg in templates.items():
            if not isinstance(cfg, dict):
                continue
            cat_id = cfg.get("catalog_id") or (single_cat_id if single_cat_id else name)
            if target_id != name and target_id != cat_id:
                continue
            undo_hook = cfg.get("undo_hook")
            if undo_hook:
                try:
                    cmd = expand_hook_cmd(str(undo_hook), base_dir)
                    subprocess.run(cmd, shell=True, cwd=str(base_dir), capture_output=True, check=False)
                except Exception as e:
                    print(f"template {name}: undo_hook error ({e})", file=sys.stderr)


def _theme_exists(name: str) -> bool:
    if not name:
        return False
    # GTK3 bundles Adwaita and Adwaita-dark as built-in GResources inside libgtk-3
    if name in ("Adwaita", "Adwaita-dark"):
        return True
    home = Path.home()
    roots = (
        home / ".themes",
        home / ".local" / "share" / "themes",
        Path("/usr/share/themes"),
    )
    return any((r / name).is_dir() for r in roots)


def _resolve_gtk_theme_for_mode(current: str, mode: str) -> str:
    """Switch a GTK theme name between its light and dark variants while preserving the base theme."""
    cur = (current or "").strip().strip("'\"")
    if not cur:
        return "Adwaita-dark" if mode == "dark" else "Adwaita"

    base = re.sub(r"([:-](?:dark|light))$", "", cur, flags=re.IGNORECASE)
    if not base:
        base = "Adwaita"

    if mode == "dark":
        if re.search(r"[:-]dark$", cur, flags=re.IGNORECASE):
            return cur
        for cand in (f"{base}-dark", f"{base}-Dark", f"{base}:dark"):
            if _theme_exists(cand):
                return cand
        return cur
    else:
        if not re.search(r"[:-]dark$", cur, flags=re.IGNORECASE):
            return cur
        for cand in (base, f"{base}-light", f"{base}-Light"):
            if _theme_exists(cand):
                return cand
        return cur


def _update_ini_section(path: Path, section: str, updates: dict[str, str], create: bool = True) -> None:
    """Update key=value pairs in an INI section while preserving all other sections/keys/comments."""
    if not path.is_file():
        if not create:
            return
        lines = [f"[{section}]"] + [f"{k}={v}" for k, v in updates.items()]
        atomic_write(path, "\n".join(lines) + "\n")
        return

    original = path.read_text(encoding="utf-8", errors="replace")
    lines = original.splitlines()
    out: list[str] = []
    in_section = False
    found_section = False
    remaining = dict(updates)
    header_re = re.compile(r"^\s*\[([^\]]+)\]\s*$")

    for line in lines:
        m = header_re.match(line)
        if m:
            if in_section and remaining:
                for k, v in remaining.items():
                    out.append(f"{k}={v}")
                remaining.clear()
            in_section = m.group(1).strip() == section
            if in_section:
                found_section = True
            out.append(line)
            continue

        if in_section and "=" in line and not line.lstrip().startswith(("#", ";")):
            key = line.split("=", 1)[0].strip()
            if key in remaining:
                out.append(f"{key}={remaining.pop(key)}")
                continue
        out.append(line)

    if in_section and remaining:
        for k, v in remaining.items():
            out.append(f"{k}={v}")
        remaining.clear()

    if not found_section and remaining:
        if out and out[-1].strip():
            out.append("")
        out.append(f"[{section}]")
        for k, v in remaining.items():
            out.append(f"{k}={v}")

    rendered = "\n".join(out) + "\n"
    if rendered != original:
        atomic_write(path, rendered)


def _sync_gsettings(mode: str) -> str:
    """Sync org.gnome.desktop.interface color-scheme (and gtk-theme).

    Updating org.gnome.desktop.interface color-scheme also triggers
    xdg-desktop-portal-gtk / xdg-desktop-portal-gnome to emit
    org.freedesktop.appearance.color-scheme (1=dark, 2=light) over D-Bus.
    """
    desired_scheme = "prefer-dark" if mode == "dark" else "prefer-light"
    resolved_gtk_theme = "Adwaita-dark" if mode == "dark" else "Adwaita"

    if not shutil.which("gsettings"):
        return resolved_gtk_theme

    # 1) color-scheme -> drives XDG Desktop Portal, GTK4/libadwaita, Chromium, Electron, Firefox, Flatpak, Qt6
    cur_scheme = subprocess.run(
        ["gsettings", "get", "org.gnome.desktop.interface", "color-scheme"],
        capture_output=True,
        text=True,
        check=False,
    )
    if cur_scheme.returncode == 0 and cur_scheme.stdout.strip().strip("'\"") != desired_scheme:
        subprocess.run(
            ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", desired_scheme],
            capture_output=True,
            check=False,
        )

    # 2) gtk-theme -> drives legacy GTK3 and toolkits checking for -dark suffix
    cur_theme_res = subprocess.run(
        ["gsettings", "get", "org.gnome.desktop.interface", "gtk-theme"],
        capture_output=True,
        text=True,
        check=False,
    )
    if cur_theme_res.returncode == 0:
        cur_theme = cur_theme_res.stdout.strip().strip("'\"")
        resolved_gtk_theme = _resolve_gtk_theme_for_mode(cur_theme, mode)
        if resolved_gtk_theme != cur_theme:
            subprocess.run(
                ["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", resolved_gtk_theme],
                capture_output=True,
                check=False,
            )

    return resolved_gtk_theme


def _sync_gtk_ini(mode: str, gtk_theme: str) -> None:
    """Sync GTK 3 & GTK 4 settings.ini (and GTK 2 .gtkrc-2.0 if present)."""
    prefer_dark = "1" if mode == "dark" else "0"
    for gtk_dir in ("gtk-3.0", "gtk-4.0"):
        ini_path = CONFIG / gtk_dir / "settings.ini"
        updates = {"gtk-application-prefer-dark-theme": prefer_dark}
        if ini_path.is_file():
            existing = ini_path.read_text(encoding="utf-8", errors="replace")
            m = re.search(r"^\s*gtk-theme-name\s*=\s*(.+?)\s*$", existing, flags=re.MULTILINE)
            if m:
                updates["gtk-theme-name"] = _resolve_gtk_theme_for_mode(m.group(1), mode)
            else:
                updates["gtk-theme-name"] = gtk_theme
        else:
            updates["gtk-theme-name"] = gtk_theme
        try:
            _update_ini_section(ini_path, "Settings", updates, create=True)
        except OSError as exc:
            print(f"apply-theme: failed updating {ini_path}: {exc}", file=sys.stderr)

    gtk2_rc = Path.home() / ".gtkrc-2.0"
    if gtk2_rc.is_file():
        try:
            original = gtk2_rc.read_text(encoding="utf-8", errors="replace")
            m = re.search(r'^(\s*gtk-theme-name\s*=\s*")([^"]+)(")', original, flags=re.MULTILINE)
            if m:
                new_theme = _resolve_gtk_theme_for_mode(m.group(2), mode)
                if new_theme != m.group(2):
                    updated = original[: m.start(2)] + new_theme + original[m.end(2) :]
                    atomic_write(gtk2_rc, updated)
        except OSError:
            pass


def _sync_cosmic_mode(mode: str) -> None:
    """Sync libcosmic dark/light preference (live-watched by COSMIC apps)."""
    cosmic_mode = CONFIG / "cosmic" / "com.system76.CosmicTheme.Mode" / "v1" / "is_dark"
    desired = "true\n" if mode == "dark" else "false\n"
    try:
        if cosmic_mode.is_file() and cosmic_mode.read_text(encoding="utf-8", errors="replace") == desired:
            return
        atomic_write(cosmic_mode, desired)
    except OSError:
        pass


def _sync_qtct_paths() -> None:
    """Repair broken cross-user color_scheme_path entries in qt5ct/qt6ct if the local file exists."""
    for tool in ("qt6ct", "qt5ct"):
        conf = CONFIG / tool / f"{tool}.conf"
        if not conf.is_file():
            continue
        try:
            text = conf.read_text(encoding="utf-8", errors="replace")
            m = re.search(r"^\s*color_scheme_path\s*=\s*(.+?)\s*$", text, flags=re.MULTILINE)
            if not m:
                continue
            raw_path = Path(os.path.expanduser(m.group(1)))
            if raw_path.is_file():
                continue
            local_candidate = CONFIG / tool / "colors" / raw_path.name
            if local_candidate.is_file():
                _update_ini_section(conf, "Appearance", {"color_scheme_path": str(local_candidate)}, create=False)
        except OSError:
            pass


def _sync_xsettingsd(gtk_theme: str) -> None:
    """Update xsettingsd Net/ThemeName and reload if xsettingsd config exists."""
    conf = CONFIG / "xsettingsd" / "xsettingsd.conf"
    if not conf.is_file():
        return
    try:
        original = conf.read_text(encoding="utf-8", errors="replace")
        m = re.search(r'^(\s*Net/ThemeName\s+")([^"]+)(")', original, flags=re.MULTILINE)
        if m and m.group(2) != gtk_theme:
            updated = original[: m.start(2)] + gtk_theme + original[m.end(2) :]
            atomic_write(conf, updated)
            if shutil.which("pkill"):
                subprocess.run(["pkill", "-HUP", "-x", "xsettingsd"], capture_output=True, check=False)
    except OSError:
        pass


def sync_system_color_scheme(mode: str) -> None:
    """Propagate light/dark preference across Linux desktop theme mechanisms."""
    gtk_theme = _sync_gsettings(mode)
    _sync_gtk_ini(mode, gtk_theme)
    _sync_cosmic_mode(mode)
    _sync_qtct_paths()
    _sync_xsettingsd(gtk_theme)


def load_cached_palettes(img: str, scheme: str) -> dict | None:
    if not QS_COLORS.is_file():
        return None
    try:
        cached = json.loads(QS_COLORS.read_text(encoding="utf-8"))
        if (
            cached.get("wallpaper") == img
            and cached.get("scheme") == scheme
            and isinstance(cached.get("dark"), dict)
            and isinstance(cached.get("light"), dict)
        ):
            return {"dark": cached["dark"], "light": cached["light"]}
    except Exception:
        pass
    return None


def main() -> int:
    if len(sys.argv) >= 3 and sys.argv[1] == "--undo":
        run_template_undo(sys.argv[2])
        return 0
    if len(sys.argv) >= 3 and sys.argv[1] == "--system-only":
        mode = sys.argv[2] if sys.argv[2] in ("dark", "light") else "dark"
        sync_system_color_scheme(mode)
        return 0
    if len(sys.argv) < 2:
        print("Usage: apply-theme.py <image_path> [dark|light] | --system-only <dark|light>", file=sys.stderr)
        return 1

    img = sys.argv[1]
    mode = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] in ("dark", "light") else "dark"
    force = "--force" in sys.argv[3:]

    # Sync system color scheme first so apps react immediately without waiting on matugen
    sync_system_color_scheme(mode)

    scheme = load_matugen_scheme()
    palettes = None if force else load_cached_palettes(img, scheme)

    if palettes is None:
        proc = subprocess.run(
            [
                "matugen",
                "image",
                img,
                "--source-color-index",
                "0",
                "-t",
                scheme,
                "--json",
                "hex",
                "--dry-run",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            print(proc.stderr, file=sys.stderr)
            return proc.returncode

        data = json.loads(proc.stdout)
        colors = data.get("colors", {})
        palettes = {
            "dark": build_palette(colors, "dark"),
            "light": build_palette(colors, "light"),
        }
        payload = {
            "dark": palettes["dark"],
            "light": palettes["light"],
            "wallpaper": img,
            "scheme": scheme,
        }
        atomic_write(QS_COLORS, json.dumps(payload, indent=2) + "\n")

    atomic_write(UMBRIEL_COLORS, build_umbriel_toml(palettes[mode]))
    process_noctalia_templates(palettes, mode, img)
    subprocess.run(["umbriel", "msg", "config-reload"], capture_output=True, check=False)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
