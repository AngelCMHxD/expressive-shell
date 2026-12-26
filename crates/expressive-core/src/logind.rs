use zbus::export::ordered_stream::OrderedStreamExt;
use std::sync::Arc;
use std::time::Duration;
use tokio::runtime::Handle;
use tracing::{info, warn};
use zbus::zvariant::OwnedFd;
use zbus::{Connection, Proxy};

/// Native `org.freedesktop.login1` D-Bus session/power control (zero `systemctl` / `loginctl` subprocesses).
pub async fn suspend_system() -> anyhow::Result<()> {
    let conn = Connection::system().await?;
    conn.call_method(
        Some("org.freedesktop.login1"),
        "/org/freedesktop/login1",
        Some("org.freedesktop.login1.Manager"),
        "Suspend",
        &(true,),
    )
    .await?;
    Ok(())
}

pub async fn reboot_system() -> anyhow::Result<()> {
    let conn = Connection::system().await?;
    conn.call_method(
        Some("org.freedesktop.login1"),
        "/org/freedesktop/login1",
        Some("org.freedesktop.login1.Manager"),
        "Reboot",
        &(true,),
    )
    .await?;
    Ok(())
}

pub async fn poweroff_system() -> anyhow::Result<()> {
    let conn = Connection::system().await?;
    conn.call_method(
        Some("org.freedesktop.login1"),
        "/org/freedesktop/login1",
        Some("org.freedesktop.login1.Manager"),
        "PowerOff",
        &(true,),
    )
    .await?;
    Ok(())
}

pub async fn lock_session() -> anyhow::Result<()> {
    let conn = Connection::system().await?;
    // Prefer locking the active graphical session via `LockSessions` (works cleanly from user daemon)
    let res = conn
        .call_method(
            Some("org.freedesktop.login1"),
            "/org/freedesktop/login1",
            Some("org.freedesktop.login1.Manager"),
            "LockSessions",
            &(),
        )
        .await;
    if res.is_err() {
        let _ = std::process::Command::new("loginctl")
            .arg("lock-session")
            .spawn();
    }
    Ok(())
}

async fn acquire_sleep_inhibitor(conn: &Connection) -> Option<OwnedFd> {
    let reply = conn
        .call_method(
            Some("org.freedesktop.login1"),
            "/org/freedesktop/login1",
            Some("org.freedesktop.login1.Manager"),
            "Inhibit",
            &("sleep", "expd", "Lock screen before suspend", "delay"),
        )
        .await;
    match reply {
        Ok(msg) => match msg.body().deserialize::<OwnedFd>() {
            Ok(fd) => Some(fd),
            Err(err) => {
                warn!("logind: failed to decode sleep inhibitor fd: {err}");
                None
            }
        },
        Err(err) => {
            warn!("logind: failed to acquire sleep delay inhibitor: {err}");
            None
        }
    }
}

/// Watches `org.freedesktop.login1.Manager.PrepareForSleep` so external suspends
/// (lid close, `systemctl suspend`, etc.) also lock the session before sleep.
/// Holds a `delay` sleep inhibitor while awake and releases it after giving the
/// lock screen a short window to draw.
///
/// `on_prepare_for_sleep` returns `true` if the session was already locked, or
/// `false` if a fresh lock was just triggered (in which case we wait 400ms before
/// releasing the inhibitor).
pub fn spawn_prepare_for_sleep_watcher(
    runtime: &Handle,
    side_by_side: bool,
    on_prepare_for_sleep: impl Fn() -> bool + Send + Sync + 'static,
) {
    if side_by_side {
        info!("logind: side-by-side mode; skipping PrepareForSleep lock watcher");
        return;
    }
    let cb = Arc::new(on_prepare_for_sleep);
    runtime.spawn(async move {
        let conn = match Connection::system().await {
            Ok(c) => c,
            Err(err) => {
                warn!("logind: system D-Bus unavailable for PrepareForSleep watcher: {err}");
                return;
            }
        };
        let proxy = match Proxy::new(
            &conn,
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
        )
        .await
        {
            Ok(p) => p,
            Err(err) => {
                warn!("logind: failed to create login1 proxy: {err}");
                return;
            }
        };
        let mut stream = match proxy.receive_signal("PrepareForSleep").await {
            Ok(s) => s,
            Err(err) => {
                warn!("logind: failed to subscribe to PrepareForSleep: {err}");
                return;
            }
        };

        let mut inhibitor = acquire_sleep_inhibitor(&conn).await;
        info!("logind: watching PrepareForSleep (inhibitor={})", inhibitor.is_some());

        while let Some(msg) = stream.next().await {
            let Ok(going_to_sleep) = msg.body().deserialize::<bool>() else {
                continue;
            };
            if going_to_sleep {
                let was_locked = cb();
                if !was_locked {
                    tokio::time::sleep(Duration::from_millis(400)).await;
                }
                // Drop inhibitor so systemd-logind proceeds into suspend immediately.
                inhibitor = None;
            } else if inhibitor.is_none() {
                inhibitor = acquire_sleep_inhibitor(&conn).await;
            }
        }
    });
}
