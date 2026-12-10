#!/usr/bin/env bash
# Force-terminate an app ("End task"), robust against stale/foreign PIDs.
# Usage: end-task.sh <app_id> [pid...]
# - Validates every reported PID (alive, owned by us, not the compositor / Xwayland)
# - Falls back to matching processes by name / executable path when PIDs are stale
# - Sends SIGTERM to the whole process tree, then SIGKILL whatever survives

APP_ID="$1"; shift
[ -z "$APP_ID" ] && exit 0

ME=$(id -u)
PROTECTED="^(umbriel|Xwayland|xwayland-satellite|qs|quickshell|systemd|dbus-daemon|pipewire|wireplumber|greetd)$"

valid_pid() {
    local p="$1"
    [ -d "/proc/$p" ] || return 1
    [ "$(stat -c %u "/proc/$p" 2>/dev/null)" = "$ME" ] || return 1
    local c; c=$(cat "/proc/$p/comm" 2>/dev/null)
    echo "$c" | grep -Eq "$PROTECTED" && return 1
    return 0
}

PIDS=""
for p in "$@"; do
    case "$p" in ''|*[!0-9]*) continue ;; esac
    valid_pid "$p" && PIDS="$PIDS $p"
done

# Name-based fallback (covers stale PIDs, XWayland apps like REAPER, wrappers)
LOW=$(printf '%s' "$APP_ID" | tr '[:upper:]' '[:lower:]')
BASE=${LOW##*.}
for name in "$LOW" "$BASE"; do
    [ -z "$name" ] && continue
    for p in $(pgrep -u "$ME" -i -x "$name" 2>/dev/null); do
        valid_pid "$p" && PIDS="$PIDS $p"
    done
    # Match executable basename (e.g. /usr/lib/REAPER/reaper) when comm is truncated
    for p in $(pgrep -u "$ME" -i -f "(^|/)${name}( |$)" 2>/dev/null); do
        valid_pid "$p" && PIDS="$PIDS $p"
    done
done

PIDS=$(printf '%s\n' $PIDS | sort -un)
if [ -z "$PIDS" ]; then
    notify-send -a "Expressive Shell" -i dialog-warning "End task" "Couldn't find a process for $APP_ID" 2>/dev/null
    exit 1
fi

# Collect full process trees (children first get killed too)
ALL="$PIDS"
for p in $PIDS; do
    for c in $(pgrep -P "$p" 2>/dev/null); do
        valid_pid "$c" && ALL="$ALL $c"
    done
done
ALL=$(printf '%s\n' $ALL | sort -un)

kill -TERM $ALL 2>/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    sleep 0.1
    ALIVE=""
    for p in $ALL; do [ -d "/proc/$p" ] && ALIVE="$ALIVE $p"; done
    [ -z "$ALIVE" ] && exit 0
done
kill -KILL $ALIVE 2>/dev/null
exit 0
