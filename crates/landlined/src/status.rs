//! `GET /v1/status`: how the machine itself is doing, for one line in the
//! phone's host list. Uptime, load, free disk, and whether it sleeps on its
//! own. Read with the tools every Mac and Linux box already has; every field is
//! optional, because a machine that cannot answer one still answers the rest.

use axum::extract::State;
use axum::http::HeaderMap;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;

use crate::api::require_token;
use crate::server::AppState;

#[derive(Serialize, Default, Debug, PartialEq)]
pub struct HostStatus {
    pub uptime_secs: Option<u64>,
    /// One-minute load average.
    pub load1: Option<f64>,
    pub cores: Option<usize>,
    /// The volume holding the home folder.
    pub disk_free_bytes: Option<u64>,
    pub disk_total_bytes: Option<u64>,
    /// Minutes idle before it sleeps on mains power, 0 for never.
    pub sleep_minutes: Option<u32>,
}

pub fn read() -> HostStatus {
    let (disk_free_bytes, disk_total_bytes) = disk().unzip();
    HostStatus {
        uptime_secs: uptime(),
        load1: load1(),
        cores: std::thread::available_parallelism().ok().map(|n| n.get()),
        disk_free_bytes,
        disk_total_bytes,
        sleep_minutes: crate::power::idle_sleep_minutes(),
    }
}

pub async fn handler(State(state): State<AppState>, headers: HeaderMap) -> Response {
    if let Err(refusal) = require_token(&state, &headers) {
        return *refusal;
    }
    // A few short subprocesses; off the async workers.
    let status = tokio::task::spawn_blocking(read).await.unwrap_or_default();
    Json(status).into_response()
}

fn command(program: &str, args: &[&str]) -> Option<String> {
    let out = std::process::Command::new(program)
        .args(args)
        .output()
        .ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

fn uptime() -> Option<u64> {
    if cfg!(target_os = "linux") {
        let text = std::fs::read_to_string("/proc/uptime").ok()?;
        return text
            .split_whitespace()
            .next()?
            .parse::<f64>()
            .ok()
            .map(|s| s as u64);
    }
    if cfg!(target_os = "macos") {
        let boot = mac_boottime(&command("sysctl", &["-n", "kern.boottime"])?)?;
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .ok()?
            .as_secs();
        return now.checked_sub(boot);
    }
    None
}

/// `{ sec = 1765000000, usec = 12345 } Thu Dec 11 ...`
fn mac_boottime(text: &str) -> Option<u64> {
    let after = text.split("sec =").nth(1)?;
    after.split(',').next()?.trim().parse().ok()
}

fn load1() -> Option<f64> {
    if cfg!(target_os = "linux") {
        let text = std::fs::read_to_string("/proc/loadavg").ok()?;
        return text.split_whitespace().next()?.parse().ok();
    }
    if cfg!(target_os = "macos") {
        // `{ 1.23 1.45 1.67 }`
        let text = command("sysctl", &["-n", "vm.loadavg"])?;
        return text
            .trim_matches(|c: char| c == '{' || c == '}' || c.is_whitespace())
            .split_whitespace()
            .next()?
            .parse()
            .ok();
    }
    None
}

/// (free, total) bytes of the volume holding the home folder, from `df -kP`.
fn disk() -> Option<(u64, u64)> {
    if !cfg!(unix) {
        return None;
    }
    let home = std::env::var("HOME").ok()?;
    df_line(&command("df", &["-kP", &home])?)
}

/// The second line of `df -kP`: device, total, used, available, ...
fn df_line(text: &str) -> Option<(u64, u64)> {
    let line = text.lines().nth(1)?;
    let fields: Vec<&str> = line.split_whitespace().collect();
    let total: u64 = fields.get(1)?.parse().ok()?;
    let free: u64 = fields.get(3)?.parse().ok()?;
    Some((free * 1024, total * 1024))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_what_the_tools_print() {
        assert_eq!(
            mac_boottime("{ sec = 1765000000, usec = 12345 } Thu Dec 11 10:00:00 2025\n"),
            Some(1_765_000_000)
        );
        let df = "Filesystem 1024-blocks Used Available Capacity Mounted on\n\
                  /dev/disk3s5 971350180 600000000 300000000 67% /System/Volumes/Data\n";
        assert_eq!(df_line(df), Some((300_000_000 * 1024, 971_350_180 * 1024)));
        assert_eq!(df_line("header only\n"), None);
    }

    #[test]
    fn this_machine_answers_something() {
        let status = read();
        assert!(status.cores.is_some());
        if cfg!(any(target_os = "macos", target_os = "linux")) {
            assert!(status.uptime_secs.is_some());
            assert!(status.load1.is_some());
            assert!(status.disk_total_bytes.is_some());
        }
    }
}
