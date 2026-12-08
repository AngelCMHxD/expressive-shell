#!/usr/bin/env python3
"""Read, surgically update (preserving comments), validate, and reload Umbriel config.toml."""

import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path

UMBRIEL_DIR = Path.home() / ".config" / "umbriel"
CONFIG_PATH = UMBRIEL_DIR / "config.toml"
OUTPUTS_PATH = UMBRIEL_DIR / "outputs.toml"
EFFECTS_DIR = Path("/usr/share/umbriel/effects")


def discover_effects() -> dict[str, list[str]]:
    found: dict[str, list[str]] = {"border": [], "cursor": [], "animation": [], "window": [], "screen": []}
    if not EFFECTS_DIR.is_dir():
        return found
    for eff in sorted(EFFECTS_DIR.rglob("effect.toml")):
        rel = eff.relative_to(EFFECTS_DIR)
        if len(rel.parts) >= 3:
            kind, name = rel.parts[0], rel.parts[1]
            found.setdefault(kind, [])
            if name not in found[kind]:
                found[kind].append(name)
    return found


def read_live_outputs() -> list[dict]:
    try:
        proc = subprocess.run(
            ["umbriel", "outputs", "--json"],
            capture_output=True,
            text=True,
            check=False,
            timeout=3,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            data = json.loads(proc.stdout)
            if isinstance(data, list):
                return data
    except Exception:
        pass
    return []


def _g(d: dict, path: str, default):
    cur = d
    for part in path.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return default
        cur = cur[part]
    return cur


def read_state() -> dict:
    cfg: dict = {}
    if CONFIG_PATH.is_file():
        cfg = tomllib.loads(CONFIG_PATH.read_text(encoding="utf-8"))

    out_cfg: dict = {}
    if OUTPUTS_PATH.is_file():
        try:
            out_cfg = tomllib.loads(OUTPUTS_PATH.read_text(encoding="utf-8"))
        except Exception:
            out_cfg = {}

    raw_binds = cfg.get("keybinds", {})
    binds = []
    for k, v in raw_binds.items():
        if isinstance(v, str):
            binds.append({
                "key": k,
                "action": v,
                "repeat": True,
                "allow_when_locked": False,
                "allow_when_inhibited": False,
            })
        elif isinstance(v, dict):
            binds.append({
                "key": k,
                "action": str(v.get("action", "")),
                "repeat": bool(v.get("repeat", True)),
                "allow_when_locked": bool(v.get("allow_when_locked", False)),
                "allow_when_inhibited": bool(v.get("allow_when_inhibited", False)),
            })

    output_overrides = {}
    for src in (out_cfg.get("output", {}), cfg.get("output", {})):
        if isinstance(src, dict):
            for name, ocfg in src.items():
                if isinstance(ocfg, dict):
                    output_overrides[name] = ocfg

    live_outputs = read_live_outputs()
    outputs = []
    for o in live_outputs:
        cname = o.get("config_name") or o.get("name") or ""
        ov = output_overrides.get(cname) or output_overrides.get(o.get("name", "")) or {}
        uniq_modes = []
        seen_m = set()
        cur_mode = ""
        for m in o.get("modes", []):
            hz = round((m.get("refresh_mhz", 60000)) / 1000.0)
            ms = f"{m.get('width', 0)}x{m.get('height', 0)}@{hz}"
            if m.get("current"):
                cur_mode = ms
            if ms not in seen_m:
                seen_m.add(ms)
                uniq_modes.append(ms)
        pos_ov = ov.get("position")
        lsize = o.get("logical_size") or {}
        lpos = o.get("position") or {}
        outputs.append({
            "name": o.get("name", ""),
            "config_name": cname,
            "description": o.get("description", cname),
            "scale": float(ov.get("scale", o.get("scale", 1.0))),
            "mode": str(ov.get("mode", cur_mode)),
            "modes": uniq_modes,
            "logical_w": int(lsize.get("width", 1920)),
            "logical_h": int(lsize.get("height", 1080)),
            "pos_x": int(pos_ov[0]) if isinstance(pos_ov, list) and len(pos_ov) >= 2 else int(lpos.get("x", 0)),
            "pos_y": int(pos_ov[1]) if isinstance(pos_ov, list) and len(pos_ov) >= 2 else int(lpos.get("y", 0)),
            "transform": str(ov.get("transform", o.get("transform", "normal"))),
            "vrr": str(ov.get("vrr", "always" if o.get("adaptive_sync") else "disabled")),
            "hdr": str(ov.get("hdr", "off")),
            "bit_depth": int(ov.get("bit_depth", 8)),
            "tearing": bool(ov.get("tearing", False)),
            "direct_scanout": bool(ov.get("direct_scanout", True)),
            "workspace_axis": str(ov.get("workspace_axis", "vertical")),
            "cyclic_workspaces": bool(ov.get("cyclic_workspaces", False)),
            "focus_at_startup": bool(ov.get("focus_at_startup", False)),
        })

    # Normalize follows_mouse (legacy bool -> enum string)
    fm = _g(cfg, "input.focus.follows_mouse", "off")
    if isinstance(fm, bool):
        fm = "sloppy" if fm else "off"

    return {
        "ok": True,
        "general": {
            "mod_key": str(_g(cfg, "general.mod_key", "Super")),
            "show_cheatsheet": bool(_g(cfg, "general.show_cheatsheet", True)),
            "xwayland": bool(_g(cfg, "general.xwayland", True)),
            "xwayland_native_resolution": bool(_g(cfg, "general.xwayland_native_resolution", False)),
            "xwayland_xsettings": bool(_g(cfg, "general.xwayland_xsettings", True)),
            "attach_modal_dialogs": bool(_g(cfg, "general.attach_modal_dialogs", True)),
            "focus_on_activate": bool(_g(cfg, "general.focus_on_activate", False)),
            "honor_restored_maximize": bool(_g(cfg, "general.honor_restored_maximize", False)),
            "nvidia_sync_workaround": bool(_g(cfg, "general.nvidia_sync_workaround", True)),
            "autostart": [str(x) for x in _g(cfg, "general.autostart", [])],
            "disable_dynamic_confirmation": bool(_g(cfg, "screencast.disable_dynamic_confirmation", False)),
        },
        "layout": {
            "mode": str(_g(cfg, "layout.mode", "scrolling")),
            "gap": int(_g(cfg, "layout.gap", 8)),
            "client_maximize": str(_g(cfg, "layout.client_maximize", "column")),
            "default_extent_fraction": float(_g(cfg, "layout.scrolling.default_extent_fraction", 0.5)),
            "center_focused": str(_g(cfg, "layout.scrolling.center_focused", "never")),
            "center_underfull_strip": bool(_g(cfg, "layout.scrolling.center_underfull_strip", True)),
            "center_on_overview_select": bool(_g(cfg, "layout.scrolling.center_on_overview_select", False)),
            "scroll_step": int(_g(cfg, "layout.scrolling.scroll_step", 60)),
            "master_position": str(_g(cfg, "layout.master.position", "left")),
            "master_width": float(_g(cfg, "layout.master.default_width_fraction", 0.55)),
            "master_new_becomes_master": bool(_g(cfg, "layout.master.new_becomes_master", False)),
            "master_new_on_top": bool(_g(cfg, "layout.master.new_on_top", True)),
            "dwindle_preserve_split": bool(_g(cfg, "layout.dwindle.preserve_split", False)),
            "dwindle_new_toward_cursor": bool(_g(cfg, "layout.dwindle.new_toward_cursor", False)),
            "stacking_drop_zones": bool(_g(cfg, "layout.stacking.drop_zones", True)),
            "tabs_default_display": str(_g(cfg, "layout.tabs.default_display", "normal")),
            "tabs_new_position": str(_g(cfg, "layout.tabs.new_tab_position", "end")),
            "tabs_middle_click_closes": bool(_g(cfg, "layout.tabs.middle_click_closes", False)),
            "tabs_scroll_switches": bool(_g(cfg, "layout.tabs.scroll_switches_tabs", True)),
            "tabs_wrap_focus": bool(_g(cfg, "layout.tabs.wrap_focus", True)),
            "struts_left": int(_g(cfg, "layout.struts.left", 0)),
            "struts_right": int(_g(cfg, "layout.struts.right", 0)),
            "struts_top": int(_g(cfg, "layout.struts.top", 0)),
            "struts_bottom": int(_g(cfg, "layout.struts.bottom", 0)),
        },
        "appearance": {
            "border_width": int(_g(cfg, "appearance.border_width", 2)),
            "outer_border_width": int(_g(cfg, "appearance.outer_border_width", 0)),
            "corner_radius": int(_g(cfg, "appearance.corner_radius", 10)),
            "drag_opacity": float(_g(cfg, "appearance.drag_opacity", 0.75)),
            "prefer_no_csd": bool(_g(cfg, "appearance.prefer_no_csd", True)),
            "opaque_fullscreen": bool(_g(cfg, "appearance.opaque_fullscreen", True)),
            "blur_enabled": bool(_g(cfg, "appearance.blur.enabled", True)),
            "blur_radius": int(_g(cfg, "appearance.blur.radius", 5)),
            "blur_passes": int(_g(cfg, "appearance.blur.passes", 2)),
            "blur_optimized": bool(_g(cfg, "appearance.blur.optimized", True)),
            "blur_client_requests": bool(_g(cfg, "appearance.blur.client_requests", True)),
            "blur_noise": float(_g(cfg, "appearance.blur.noise", 0.02)),
            "blur_brightness": float(_g(cfg, "appearance.blur.brightness", 0.9)),
            "blur_contrast": float(_g(cfg, "appearance.blur.contrast", 0.9)),
            "blur_saturation": float(_g(cfg, "appearance.blur.saturation", 1.1)),
            "shadow_enabled": bool(_g(cfg, "appearance.shadow.enabled", True)),
            "shadow_softness": int(_g(cfg, "appearance.shadow.softness", 10)),
            "shadow_offset_x": int(_g(cfg, "appearance.shadow.offset_x", 2)),
            "shadow_offset_y": int(_g(cfg, "appearance.shadow.offset_y", 2)),
            "title_bar_mode": str(_g(cfg, "appearance.title_bar.mode", "off")),
            "title_bar_height": int(_g(cfg, "appearance.title_bar.height", 28)),
            "title_bar_button_position": str(_g(cfg, "appearance.title_bar.button_position", "right")),
            "title_bar_title_align": str(_g(cfg, "appearance.title_bar.title_align", "left")),
            "title_bar_button_glyph": str(_g(cfg, "appearance.title_bar.button_glyph", "hover")),
            "title_bar_button_bg": bool(_g(cfg, "appearance.title_bar.button_background", True)),
            "tab_bar_visible": bool(_g(cfg, "appearance.tab_bar.visible", True)),
            "tab_bar_style": str(_g(cfg, "appearance.tab_bar.style", "titles")),
            "tab_bar_position": str(_g(cfg, "appearance.tab_bar.position", "top")),
            "tab_bar_height": int(_g(cfg, "appearance.tab_bar.height", 24)),
            "tab_bar_hide_when_single": bool(_g(cfg, "appearance.tab_bar.hide_when_single", False)),
            "tab_bar_overflow": str(_g(cfg, "appearance.tab_bar.overflow", "scroll")),
        },
        "effects": {
            "border": str(_g(cfg, "effects.border", "")),
            "border_unfocused": bool(_g(cfg, "effects.border_unfocused", False)),
            "cursor": str(_g(cfg, "effects.cursor", "")),
            "window": str(_g(cfg, "effects.window", "")),
            "screen": str(_g(cfg, "effects.screen", "")),
            "in_capture": bool(_g(cfg, "effects.in_capture", False)),
            "max_fps": int(_g(cfg, "effects.max_fps", 0)),
            "anim_enabled": bool(_g(cfg, "animation.enabled", True)),
            "anim_duration_ms": int(_g(cfg, "animation.duration_ms", 250)),
            "windows_in_style": str(_g(cfg, "animation.windows_in.style", "popin")),
            "windows_out_style": str(_g(cfg, "animation.windows_out.style", "popin")),
            "workspace_style": str(_g(cfg, "animation.workspaces.style", "slide")),
            "drag_physics": bool(_g(cfg, "animation.windows_drag.physics", False)),
            "dim_unfocused_enabled": bool(_g(cfg, "animation.dim_unfocused.enabled", False)),
            "dim_unfocused_dim": float(_g(cfg, "animation.dim_unfocused.dim", 0.0)),
            "dialogs_dim": float(_g(cfg, "animation.dialogs.dim", 0.3)),
            "scratchpad_dim": float(_g(cfg, "animation.scratchpad.dim", 0.8)),
            "scratchpad_blur": bool(_g(cfg, "animation.scratchpad.blur", False)),
            "layers_enabled": bool(_g(cfg, "animation.layers.enabled", False)),
        },
        "overview": {
            "zoom": float(_g(cfg, "overview.zoom", 0.5)),
            "background_blur": bool(_g(cfg, "overview.background_blur", True)),
            "titles": bool(_g(cfg, "overview.titles", True)),
            "close_buttons": bool(_g(cfg, "overview.close_buttons", True)),
            "shortcuts": bool(_g(cfg, "overview.shortcuts", True)),
            "workspace_wallpaper": bool(_g(cfg, "overview.workspace_wallpaper", True)),
            "spread_all_outputs": bool(_g(cfg, "overview.spread.all_outputs", True)),
            "spread_all_workspaces": bool(_g(cfg, "overview.spread.all_workspaces", True)),
            "tl_enabled": bool(_g(cfg, "hot_corners.top_left.enabled", False)),
            "tl_delay_ms": int(_g(cfg, "hot_corners.top_left.delay_ms", 500)),
            "tr_enabled": bool(_g(cfg, "hot_corners.top_right.enabled", False)),
            "bl_enabled": bool(_g(cfg, "hot_corners.bottom_left.enabled", False)),
            "br_enabled": bool(_g(cfg, "hot_corners.bottom_right.enabled", False)),
        },
        "input": {
            "follows_mouse": str(fm),
            "hover_raises": bool(_g(cfg, "input.focus.hover_raises", True)),
            "refocus_raises": bool(_g(cfg, "input.focus.refocus_raises", True)),
            "numlock_toggle": bool(_g(cfg, "input.keyboard.numlock_toggle", False)),
            "repeat_delay": int(_g(cfg, "input.keyboard.repeat_delay", 600)),
            "repeat_rate": int(_g(cfg, "input.keyboard.repeat_rate", 25)),
            "track_layout": str(_g(cfg, "input.keyboard.track_layout", "global")),
            "tp_enabled": bool(_g(cfg, "input.touchpad.enabled", True)),
            "tp_natural_scroll": bool(_g(cfg, "input.touchpad.natural_scroll", False)),
            "tp_tap": bool(_g(cfg, "input.touchpad.tap", True)),
            "tp_tap_and_drag": bool(_g(cfg, "input.touchpad.tap_and_drag", True)),
            "tp_dwt": bool(_g(cfg, "input.touchpad.disable_while_typing", True)),
            "tp_disable_ext": bool(_g(cfg, "input.touchpad.disable_on_external_mouse", False)),
            "tp_click_method": str(_g(cfg, "input.touchpad.click_method", "button_areas")),
            "tp_scroll_method": str(_g(cfg, "input.touchpad.scroll_method", "two_finger")),
            "tp_sensitivity": float(_g(cfg, "input.touchpad.sensitivity", 0.0)),
            "tp_accel": str(_g(cfg, "input.touchpad.accel_profile", "adaptive")),
            "mouse_natural_scroll": bool(_g(cfg, "input.mouse.natural_scroll", False)),
            "mouse_sensitivity": float(_g(cfg, "input.mouse.sensitivity", 0.0)),
            "mouse_accel": str(_g(cfg, "input.mouse.accel_profile", "adaptive")),
            "middle_click_paste": bool(_g(cfg, "input.middle_click_paste", True)),
            "client_window_drag": bool(_g(cfg, "input.client_window_drag", True)),
            "window_drag_toggle": str(_g(cfg, "input.window_drag_toggle", "none")),
            "mod_right_double_click": str(_g(cfg, "input.mod_right_double_click", "none")),
            "cursor_size": int(_g(cfg, "input.cursor.size", 24)),
            "cursor_follows_focus": bool(_g(cfg, "input.cursor.follows_focus", False)),
            "cursor_hardware": bool(_g(cfg, "input.cursor.hardware_cursor", True)),
            "cursor_hide_typing": bool(_g(cfg, "input.cursor.hide_when_typing", False)),
            "cursor_hide_touch": bool(_g(cfg, "input.cursor.hide_on_touch", True)),
        },
        "keybinds": binds,
        "outputs": outputs,
        "available_effects": discover_effects(),
    }


def format_toml_value(val) -> str:
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, int):
        return str(val)
    if isinstance(val, float):
        s = f"{val:.3f}".rstrip("0").rstrip(".")
        return s if "." in s else s + ".0"
    if isinstance(val, str):
        escaped = val.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'
    if isinstance(val, list):
        if all(isinstance(x, str) for x in val) and len(val) > 2:
            inner = ",\n".join(f"  {format_toml_value(x)}" for x in val)
            return f"[\n{inner},\n]"
        return "[" + ", ".join(format_toml_value(x) for x in val) + "]"
    if isinstance(val, dict):
        parts = [f"{k} = {format_toml_value(v)}" for k, v in val.items()]
        return "{ " + ", ".join(parts) + " }"
    return str(val)


def find_section_bounds(lines: list[str], section: str) -> tuple[int, int, bool]:
    active_re = re.compile(rf"^\s*\[{re.escape(section)}\]\s*(?:#.*)?$")
    commented_re = re.compile(rf"^\s*#\s*\[{re.escape(section)}\]\s*(?:#.*)?$")

    for commented in (False, True):
        pat = commented_re if commented else active_re
        for i, line in enumerate(lines):
            if pat.match(line):
                end = len(lines)
                for j in range(i + 1, len(lines)):
                    stripped = lines[j].strip()
                    if stripped.startswith("[") and not stripped.startswith("[#"):
                        end = j
                        break
                    if commented and re.match(r"^\s*#\s*\[", lines[j]):
                        end = j
                        break
                return i, end, commented
    return -1, -1, False


def _statement_span(lines: list[str], start: int, end: int) -> int:
    in_sq = False
    in_dq = False
    depth = 0
    for idx in range(start, end):
        s = lines[idx]
        j = 0
        while j < len(s):
            ch = s[j]
            if ch == "\\" and in_dq:
                j += 2
                continue
            if ch == '"' and not in_sq:
                in_dq = not in_dq
            elif ch == "'" and not in_dq:
                in_sq = not in_sq
            elif not in_sq and not in_dq:
                if ch == "#":
                    break
                if ch in "[{":
                    depth += 1
                elif ch in "]}":
                    depth -= 1
            j += 1
        if depth <= 0:
            return idx
    return start


def set_toml_key(text: str, section: str, key: str, value) -> str:
    lines = text.splitlines()
    hdr_idx, end_idx, was_commented = find_section_bounds(lines, section)
    key_str = format_toml_value(key) if re.search(r"[^A-Za-z0-9_-]", key) else key
    new_line = None if value is None else f"{key_str} = {format_toml_value(value)}"

    if hdr_idx == -1:
        if new_line is None:
            return text
        if lines and lines[-1].strip():
            lines.append("")
        lines.append(f"[{section}]")
        lines.append(new_line)
        return "\n".join(lines) + "\n"

    if was_commented:
        if new_line is None:
            return text
        lines[hdr_idx] = f"[{section}]"

    escaped_key = re.escape(key)
    active_key_re = re.compile(rf'^(\s*)(?:"{escaped_key}"|{escaped_key})\s*=')
    commented_key_re = re.compile(rf'^(\s*)#\s*(?:"{escaped_key}"|{escaped_key})\s*=')

    for i in range(hdr_idx + 1, end_idx):
        if active_key_re.match(lines[i]):
            span_end = _statement_span(lines, i, end_idx)
            if new_line is None:
                del lines[i : span_end + 1]
            else:
                lines[i : span_end + 1] = new_line.splitlines()
            return "\n".join(lines) + "\n"

    if new_line is None:
        return "\n".join(lines) + "\n"

    for i in range(hdr_idx + 1, end_idx):
        if commented_key_re.match(lines[i]):
            lines[i : i + 1] = new_line.splitlines()
            return "\n".join(lines) + "\n"

    insert_at = end_idx
    while insert_at > hdr_idx + 1 and not lines[insert_at - 1].strip():
        insert_at -= 1
    lines[insert_at:insert_at] = new_line.splitlines()
    return "\n".join(lines) + "\n"


def ensure_effect_include(text: str, kind: str, name: str) -> str:
    cfg = tomllib.loads(text)
    files = [str(x) for x in cfg.get("include", {}).get("files", [])]
    prefix = f"/usr/share/umbriel/effects/{kind}/"
    files = [f for f in files if not f.startswith(prefix)]
    if name:
        eff_path = f"{prefix}{name}/effect.toml"
        if Path(eff_path).is_file() and eff_path not in files:
            files.append(eff_path)
    return set_toml_key(text, "include", "files", files)


def apply_updates(payload: dict) -> dict:
    if not CONFIG_PATH.is_file():
        return {"ok": False, "error": f"Missing {CONFIG_PATH}"}

    orig_config = CONFIG_PATH.read_text(encoding="utf-8")
    orig_outputs = OUTPUTS_PATH.read_text(encoding="utf-8") if OUTPUTS_PATH.is_file() else None
    text = orig_config
    out_text = orig_outputs

    action = payload.get("action", "batch")

    if action == "set_effect":
        kind = str(payload.get("kind", "border"))
        name = str(payload.get("name", ""))
        text = ensure_effect_include(text, kind, name)
        text = set_toml_key(text, "effects", kind, name if name else None)

    elif action == "set_workspace_style":
        style = str(payload.get("style", "slide"))
        if style == "reveal":
            cfg = tomllib.loads(text)
            files = [str(x) for x in cfg.get("include", {}).get("files", [])]
            wipe = "/usr/share/umbriel/effects/animation/workspace_wipe/effect.toml"
            if Path(wipe).is_file() and wipe not in files:
                files.append(wipe)
                text = set_toml_key(text, "include", "files", files)
            text = set_toml_key(text, "animation.workspaces", "style", "reveal")
            text = set_toml_key(text, "animation.workspaces", "effect", "workspace_wipe")
        else:
            text = set_toml_key(text, "animation.workspaces", "style", "slide")
            text = set_toml_key(text, "animation.workspaces", "effect", None)

    elif action == "set_bind":
        old_key = payload.get("old_key", "")
        key = payload.get("key", "").strip()
        act = payload.get("bind_action", "").strip()
        if not key or not act:
            return {"ok": False, "error": "Key and action are required"}
        if old_key and old_key != key:
            text = set_toml_key(text, "keybinds", old_key, None)
        repeat = bool(payload.get("repeat", True))
        allow_locked = bool(payload.get("allow_when_locked", False))
        allow_inhib = bool(payload.get("allow_when_inhibited", False))
        if repeat and not allow_locked and not allow_inhib:
            val = act
        else:
            val = {"action": act}
            if not repeat:
                val["repeat"] = False
            if allow_locked:
                val["allow_when_locked"] = True
            if allow_inhib:
                val["allow_when_inhibited"] = True
        text = set_toml_key(text, "keybinds", key, val)

    elif action == "delete_bind":
        key = payload.get("key", "")
        if key:
            text = set_toml_key(text, "keybinds", key, None)

    elif action == "set_outputs_positions":
        positions = payload.get("positions") or []
        if not positions:
            return {"ok": False, "error": "No output positions provided"}
        target_is_outputs = OUTPUTS_PATH.is_file()
        tgt = out_text if target_is_outputs and out_text is not None else text
        min_x = min(int(p.get("x", 0)) for p in positions)
        min_y = min(int(p.get("y", 0)) for p in positions)
        for p in positions:
            cname = str(p.get("config_name", ""))
            if not cname:
                continue
            sec = f'output."{cname}"'
            nx = int(p.get("x", 0)) - min_x
            ny = int(p.get("y", 0)) - min_y
            tgt = set_toml_key(tgt, sec, "position", [nx, ny])
        if target_is_outputs and out_text is not None:
            out_text = tgt
            cfg = tomllib.loads(text)
            opt_files = [str(x) for x in cfg.get("include", {}).get("optional", {}).get("files", [])]
            if "outputs.toml" not in opt_files:
                opt_files.append("outputs.toml")
                text = set_toml_key(text, "include.optional", "files", opt_files)
        else:
            text = tgt

    elif action == "set_output":
        cname = payload.get("config_name", "")
        if not cname:
            return {"ok": False, "error": "Missing output name"}
        target_is_outputs = OUTPUTS_PATH.is_file()
        tgt = out_text if target_is_outputs and out_text is not None else text
        sec = f'output."{cname}"'
        for k in ("scale", "mode", "transform", "vrr", "hdr", "bit_depth", "tearing", "direct_scanout", "workspace_axis", "cyclic_workspaces", "focus_at_startup"):
            if k in payload:
                tgt = set_toml_key(tgt, sec, k, payload[k])
        if target_is_outputs and out_text is not None:
            out_text = tgt
            cfg = tomllib.loads(text)
            opt_files = [str(x) for x in cfg.get("include", {}).get("optional", {}).get("files", [])]
            if "outputs.toml" not in opt_files:
                opt_files.append("outputs.toml")
                text = set_toml_key(text, "include.optional", "files", opt_files)
        else:
            text = tgt

    else:
        updates = payload.get("updates") or ([payload] if "section" in payload else [])
        for u in updates:
            text = set_toml_key(text, str(u["section"]), str(u["key"]), u.get("value"))

    try:
        tomllib.loads(text)
        if out_text is not None:
            tomllib.loads(out_text)
    except Exception as e:
        return {"ok": False, "error": f"TOML syntax error: {e}"}

    CONFIG_PATH.write_text(text, encoding="utf-8")
    if out_text is not None:
        OUTPUTS_PATH.write_text(out_text, encoding="utf-8")

    val_proc = subprocess.run(["umbriel", "config", "validate"], capture_output=True, text=True, check=False)
    if val_proc.returncode != 0:
        CONFIG_PATH.write_text(orig_config, encoding="utf-8")
        if orig_outputs is not None:
            OUTPUTS_PATH.write_text(orig_outputs, encoding="utf-8")
        err = (val_proc.stderr or val_proc.stdout or "Validation failed").strip()
        return {"ok": False, "error": err}

    subprocess.run(["umbriel", "msg", "config-reload"], capture_output=True, check=False)
    res = read_state()
    res["saved"] = True
    return res


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "read"
    if cmd == "read":
        print(json.dumps(read_state()))
        return 0
    if cmd == "set":
        payload = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
        print(json.dumps(apply_updates(payload)))
        return 0
    print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
