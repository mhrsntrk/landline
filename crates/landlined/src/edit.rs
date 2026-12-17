//! One file, edited on the phone: `landlined edit <file>`.
//!
//! The command reads the file and writes it back itself. The daemon only
//! relays text between that command and the phone, by an id the command
//! created, the same way `landlined send` fills the outbox. So no request from
//! the phone ever names a path, and the file is written by whoever ran the
//! command: `sudo landlined edit /etc/hosts` works, and the daemon never needs
//! rights it does not already have.
//!
//! Text only, UTF-8, at most [`MAX_EDIT_BYTES`]. A phone is a place to fix a
//! config file, not to hold a log.

use std::sync::{Arc, Mutex};

use axum::extract::{Path as UrlPath, State};
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;
use tokio::sync::oneshot;

use crate::api::{err, require_token};
use crate::auth;
use crate::server::AppState;

/// The largest file `landlined edit` hands to the phone.
pub const MAX_EDIT_BYTES: usize = 1024 * 1024;

/// Edits waiting at once. Each one is a command blocked in someone's shell, so
/// more than a handful means something is looping.
#[cfg_attr(not(unix), allow(dead_code))]
const MAX_OPEN_EDITS: usize = 16;

/// How an edit ended, as the waiting command is told.
#[derive(Debug, PartialEq, Eq)]
pub enum Outcome {
    Saved(String),
    Cancelled,
}

struct Entry {
    id: String,
    name: String,
    text: String,
    opened_at: i64,
    reply: oneshot::Sender<Outcome>,
}

/// The edits waiting for the phone.
#[derive(Clone, Default)]
pub struct Edits {
    entries: Arc<Mutex<Vec<Entry>>>,
}

#[derive(Serialize, Debug, PartialEq, Eq)]
pub struct EditSummary {
    pub id: String,
    pub name: String,
    pub bytes: usize,
    pub opened_at: i64,
}

impl Edits {
    pub fn new() -> Self {
        Edits::default()
    }

    /// Registers a file's text and returns its id and where the answer will
    /// arrive. Reached only from the admin socket, so Unix only.
    #[cfg_attr(not(unix), allow(dead_code))]
    pub fn open(
        &self,
        name: &str,
        text: String,
    ) -> Result<(String, oneshot::Receiver<Outcome>), &'static str> {
        if text.len() > MAX_EDIT_BYTES {
            return Err("file too large to edit on the phone");
        }
        let mut entries = self.entries.lock().unwrap();
        if entries.len() >= MAX_OPEN_EDITS {
            return Err("too many edits already waiting for the phone");
        }
        let (reply, receiver) = oneshot::channel();
        let id = auth::random_hex(8);
        entries.push(Entry {
            id: id.clone(),
            name: name.to_string(),
            text,
            opened_at: crate::session::now_unix(),
            reply,
        });
        Ok((id, receiver))
    }

    /// The command went away (Ctrl-C, a closed terminal). Nothing to answer.
    #[cfg_attr(not(unix), allow(dead_code))]
    pub fn abandon(&self, id: &str) {
        self.entries.lock().unwrap().retain(|entry| entry.id != id);
    }

    pub fn list(&self) -> Vec<EditSummary> {
        let entries = self.entries.lock().unwrap();
        let mut list: Vec<EditSummary> = entries
            .iter()
            .map(|entry| EditSummary {
                id: entry.id.clone(),
                name: entry.name.clone(),
                bytes: entry.text.len(),
                opened_at: entry.opened_at,
            })
            .collect();
        list.sort_by_key(|a| std::cmp::Reverse(a.opened_at));
        list
    }

    pub fn text(&self, id: &str) -> Option<String> {
        let entries = self.entries.lock().unwrap();
        entries
            .iter()
            .find(|entry| entry.id == id)
            .map(|entry| entry.text.clone())
    }

    /// Ends an edit and tells the waiting command. False for an unknown id.
    pub fn finish(&self, id: &str, outcome: Outcome) -> bool {
        let entry = {
            let mut entries = self.entries.lock().unwrap();
            let Some(index) = entries.iter().position(|entry| entry.id == id) else {
                return false;
            };
            entries.remove(index)
        };
        // A command that has already gone cannot be told; the edit is over
        // either way.
        let _ = entry.reply.send(outcome);
        true
    }
}

// ---- HTTP ----

/// `GET /v1/edits`: files waiting to be edited, newest first.
pub async fn list_handler(State(state): State<AppState>, headers: HeaderMap) -> Response {
    if let Err(refusal) = require_token(&state, &headers) {
        return *refusal;
    }
    Json(state.edits.list()).into_response()
}

/// `GET /v1/edits/{id}`: the text, exactly as read.
pub async fn get_handler(
    State(state): State<AppState>,
    UrlPath(id): UrlPath<String>,
    headers: HeaderMap,
) -> Response {
    if let Err(refusal) = require_token(&state, &headers) {
        return *refusal;
    }
    match state.edits.text(&id) {
        Some(text) => (
            [
                (header::CONTENT_TYPE, "text/plain; charset=utf-8"),
                (header::CACHE_CONTROL, "no-store"),
            ],
            text,
        )
            .into_response(),
        None => err(StatusCode::NOT_FOUND, "no_such_edit"),
    }
}

/// `PUT /v1/edits/{id}`: save. The body is the whole new text, UTF-8.
pub async fn put_handler(
    State(state): State<AppState>,
    UrlPath(id): UrlPath<String>,
    headers: HeaderMap,
    body: axum::body::Bytes,
) -> Response {
    if let Err(refusal) = require_token(&state, &headers) {
        return *refusal;
    }
    if body.len() > MAX_EDIT_BYTES {
        return err(StatusCode::PAYLOAD_TOO_LARGE, "too_large");
    }
    let Ok(text) = String::from_utf8(body.to_vec()) else {
        return err(StatusCode::BAD_REQUEST, "not_utf8");
    };
    if state.edits.finish(&id, Outcome::Saved(text)) {
        StatusCode::NO_CONTENT.into_response()
    } else {
        err(StatusCode::NOT_FOUND, "no_such_edit")
    }
}

/// `DELETE /v1/edits/{id}`: cancel. The file is not touched.
pub async fn delete_handler(
    State(state): State<AppState>,
    UrlPath(id): UrlPath<String>,
    headers: HeaderMap,
) -> Response {
    if let Err(refusal) = require_token(&state, &headers) {
        return *refusal;
    }
    if state.edits.finish(&id, Outcome::Cancelled) {
        StatusCode::NO_CONTENT.into_response()
    } else {
        err(StatusCode::NOT_FOUND, "no_such_edit")
    }
}

// ---- the command ----

/// `landlined edit <file>`: blocks until the phone saves or cancels.
///
/// Exits 0 when saved (or saved unchanged) and 1 when cancelled, so it works
/// as `$EDITOR`: `git commit` with a cancelled message aborts.
#[cfg(unix)]
pub fn run(path: &str) -> anyhow::Result<()> {
    use anyhow::Context;

    let target = resolve(path)?;
    let original = match std::fs::read(&target) {
        Ok(bytes) => Some(bytes),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(e).with_context(|| format!("cannot read {path}")),
    };
    let bytes = original.clone().unwrap_or_default();
    if bytes.len() > MAX_EDIT_BYTES {
        anyhow::bail!("{path} is over 1 MiB, too large to edit on the phone");
    }
    let text = String::from_utf8(bytes).map_err(|_| {
        anyhow::anyhow!("{path} is not UTF-8 text, so it cannot be edited on the phone")
    })?;
    let name = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.to_string());

    let op = serde_json::json!({ "op": "edit", "name": name, "text": text }).to_string();
    eprintln!(
        "Editing {name} in Landline on your phone. Save or cancel there; Ctrl-C here gives up."
    );
    let response = crate::admin_request(&op)?;
    let parsed: serde_json::Value = serde_json::from_str(&response)
        .with_context(|| format!("unexpected daemon response: {response}"))?;
    if let Some(message) = parsed.get("error").and_then(|e| e.as_str()) {
        anyhow::bail!("{message}");
    }
    let Some(saved) = parsed.get("saved").and_then(|s| s.as_str()) else {
        eprintln!("{name}: cancelled, not saved");
        std::process::exit(1);
    };
    if saved == text && original.is_some() {
        eprintln!("{name}: unchanged");
        return Ok(());
    }
    let now = std::fs::read(&target).ok();
    if now != original {
        let aside = target.with_file_name(format!("{name}.landline"));
        std::fs::write(&aside, saved)
            .with_context(|| format!("cannot write {}", aside.display()))?;
        anyhow::bail!(
            "{name} changed on this machine while you edited it, so it was left alone. Your version is in {}",
            aside.display()
        );
    }
    write_in_place(&target, saved.as_bytes())?;
    eprintln!("{name}: saved");
    Ok(())
}

#[cfg(windows)]
pub fn run(_path: &str) -> anyhow::Result<()> {
    anyhow::bail!("`edit` needs the admin socket, which is not on Windows yet")
}

/// The file the command will write: symlinks followed, so the link survives,
/// and a file that does not exist yet allowed in a folder that does.
#[cfg(unix)]
fn resolve(path: &str) -> anyhow::Result<std::path::PathBuf> {
    use anyhow::Context;
    if let Ok(resolved) = std::fs::canonicalize(path) {
        if resolved.is_dir() {
            anyhow::bail!("{path} is a folder");
        }
        return Ok(resolved);
    }
    let path = std::path::Path::new(path);
    let name = path.file_name().context("no file name")?;
    let parent = match path.parent() {
        Some(p) if !p.as_os_str().is_empty() => p,
        _ => std::path::Path::new("."),
    };
    let parent = std::fs::canonicalize(parent)
        .with_context(|| format!("{} does not exist", parent.display()))?;
    Ok(parent.join(name))
}

/// Writes beside the file and renames over it, so a reader never sees half a
/// file, keeping its permissions and, when root writes it, its owner.
#[cfg(unix)]
fn write_in_place(target: &std::path::Path, bytes: &[u8]) -> anyhow::Result<()> {
    use anyhow::Context;
    use std::io::Write;
    use std::os::unix::fs::MetadataExt;

    let existing = std::fs::metadata(target).ok();
    let name = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let temp = target.with_file_name(format!(".{name}.landline-{}", auth::random_hex(4)));
    let result = (|| -> anyhow::Result<()> {
        let mut file = std::fs::File::create(&temp).with_context(|| {
            format!(
                "cannot write in {}",
                temp.parent().unwrap_or(target).display()
            )
        })?;
        file.write_all(bytes)?;
        file.sync_all()?;
        if let Some(meta) = &existing {
            std::fs::set_permissions(&temp, meta.permissions())?;
            if meta.uid() != std::fs::metadata(&temp)?.uid() {
                std::os::unix::fs::chown(&temp, Some(meta.uid()), Some(meta.gid()))?;
            }
        }
        std::fs::rename(&temp, target)
            .with_context(|| format!("cannot replace {}", target.display()))?;
        Ok(())
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&temp);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn save_reaches_the_waiting_command() {
        let edits = Edits::new();
        let (id, rx) = edits.open("hosts", "a\tb\r\nc".into()).unwrap();
        assert_eq!(edits.list()[0].name, "hosts");
        assert_eq!(edits.text(&id).unwrap(), "a\tb\r\nc");
        assert!(edits.finish(&id, Outcome::Saved("x\n".into())));
        assert_eq!(rx.await.unwrap(), Outcome::Saved("x\n".into()));
        assert!(edits.list().is_empty());
        assert!(!edits.finish(&id, Outcome::Cancelled));
    }

    #[tokio::test]
    async fn cancel_and_abandon() {
        let edits = Edits::new();
        let (id, rx) = edits.open("a", String::new()).unwrap();
        assert!(edits.finish(&id, Outcome::Cancelled));
        assert_eq!(rx.await.unwrap(), Outcome::Cancelled);
        let (id, _rx) = edits.open("b", String::new()).unwrap();
        edits.abandon(&id);
        assert!(edits.text(&id).is_none());
    }

    #[test]
    fn limits() {
        let edits = Edits::new();
        assert!(edits.open("big", "x".repeat(MAX_EDIT_BYTES + 1)).is_err());
        let held: Vec<_> = (0..MAX_OPEN_EDITS)
            .map(|i| edits.open(&i.to_string(), String::new()).unwrap())
            .collect();
        assert!(edits.open("one more", String::new()).is_err());
        drop(held);
    }

    #[cfg(unix)]
    #[test]
    fn write_in_place_keeps_mode_and_symlink() {
        use std::os::unix::fs::PermissionsExt;
        let dir = std::env::temp_dir().join(format!("landline-edit-{}", auth::random_hex(4)));
        std::fs::create_dir_all(&dir).unwrap();
        let real = dir.join("real.conf");
        std::fs::write(&real, "old").unwrap();
        std::fs::set_permissions(&real, std::fs::Permissions::from_mode(0o640)).unwrap();
        let link = dir.join("link.conf");
        std::os::unix::fs::symlink(&real, &link).unwrap();
        let target = resolve(link.to_str().unwrap()).unwrap();
        write_in_place(&target, b"new\r\n").unwrap();
        assert_eq!(std::fs::read(&real).unwrap(), b"new\r\n");
        assert!(std::fs::symlink_metadata(&link)
            .unwrap()
            .file_type()
            .is_symlink());
        assert_eq!(
            std::fs::metadata(&real).unwrap().permissions().mode() & 0o777,
            0o640
        );
        let fresh = resolve(dir.join("new.txt").to_str().unwrap()).unwrap();
        assert_eq!(fresh.file_name().unwrap(), "new.txt");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
