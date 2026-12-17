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
    use std::os::unix::fs::MetadataExt;

    let target = resolve(path)?;
    let dir = target.parent().context("no folder")?.to_path_buf();
    refuse_shared_folder_as_root(&dir)?;
    let original = match std::fs::read(&target) {
        Ok(bytes) => Some(bytes),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(e).with_context(|| format!("cannot read {path}")),
    };
    let identity = std::fs::metadata(&target).ok().map(|m| (m.dev(), m.ino()));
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
    // Before the phone is involved: finding out we cannot write only after
    // someone has typed their change would be the worst time.
    preflight(&target, &dir).map_err(|e| {
        anyhow::anyhow!(
            "cannot write {}: {e}. If it needs root, run `sudo landlined edit {path}`",
            target.display()
        )
    })?;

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
    // From here on the phone believes it saved, so the text is never dropped:
    // if it cannot go where it belongs, it goes somewhere it can be found.
    let now = std::fs::read(&target).ok();
    let now_identity = std::fs::metadata(&target).ok().map(|m| (m.dev(), m.ino()));
    if now != original || now_identity != identity {
        let kept = keep_aside(&target, saved.as_bytes())?;
        anyhow::bail!(
            "{name} changed on this machine while you edited it, so it was left alone. Your version is in {}",
            kept.display()
        );
    }
    if let Err(err) = write_in_place(&target, saved.as_bytes()) {
        let kept = keep_aside(&target, saved.as_bytes())?;
        anyhow::bail!(
            "could not write {name} ({err:#}). Your version is in {}",
            kept.display()
        );
    }
    eprintln!("{name}: saved");
    Ok(())
}

/// Root writing into a folder another user can change could be steered into
/// writing somewhere else entirely, so, as `sudoedit` does, it is refused.
#[cfg(unix)]
fn refuse_shared_folder_as_root(dir: &std::path::Path) -> anyhow::Result<()> {
    use std::os::unix::fs::MetadataExt;
    // SAFETY: geteuid has no preconditions and cannot fail.
    if unsafe { libc::geteuid() } != 0 {
        return Ok(());
    }
    let meta = std::fs::metadata(dir)?;
    let others_write = meta.mode() & 0o002 != 0 || (meta.mode() & 0o020 != 0 && meta.gid() != 0);
    if meta.uid() != 0 || others_write {
        anyhow::bail!(
            "{} can be changed by another user, so editing there as root is refused. Run `landlined edit` as that user, without sudo",
            dir.display()
        );
    }
    Ok(())
}

/// The process umask. Reading it means setting it, so it is set straight
/// back; the command is single-threaded at this point.
#[cfg(unix)]
// `mode_t` is u16 on macOS and u32 on Linux, so the conversion is needed on one
// and a no-op on the other.
#[allow(clippy::useless_conversion)]
fn current_umask() -> u32 {
    // SAFETY: umask has no preconditions and cannot fail.
    let mask = unsafe { libc::umask(0o077) };
    unsafe { libc::umask(mask) };
    u32::from(mask)
}

/// A file only we can read, created fresh: never follows a link someone left
/// at that name, and never exists for a moment with looser permissions.
#[cfg(unix)]
fn create_private(path: &std::path::Path) -> std::io::Result<std::fs::File> {
    use std::os::unix::fs::OpenOptionsExt;
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)
}

#[cfg(unix)]
fn temp_beside(target: &std::path::Path, tag: &str) -> std::path::PathBuf {
    let name = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    target.with_file_name(format!(".{name}.landline-{tag}-{}", auth::random_hex(4)))
}

/// Can the save happen at all: a file can be made beside the target, or at
/// least the target itself can be written.
#[cfg(unix)]
fn preflight(target: &std::path::Path, dir: &std::path::Path) -> std::io::Result<()> {
    let probe = temp_beside(target, "probe");
    match create_private(&probe) {
        Ok(_) => std::fs::remove_file(&probe),
        Err(err) => {
            if target.exists() {
                std::fs::OpenOptions::new()
                    .write(true)
                    .open(target)
                    .map(|_| ())
            } else {
                Err(std::io::Error::new(
                    err.kind(),
                    format!("{} is not writable: {err}", dir.display()),
                ))
            }
        }
    }
}

/// Puts the phone's text beside the file, or failing that in the temporary
/// folder, readable only by its owner, and says where.
#[cfg(unix)]
fn keep_aside(target: &std::path::Path, bytes: &[u8]) -> anyhow::Result<std::path::PathBuf> {
    use std::io::Write;
    use std::os::unix::fs::MetadataExt;
    let name = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".into());
    let owner = std::fs::metadata(target).ok().map(|m| (m.uid(), m.gid()));
    let beside = target.with_file_name(format!("{name}.landline-{}", auth::random_hex(4)));
    let elsewhere = std::env::temp_dir().join(format!("{name}.landline-{}", auth::random_hex(4)));
    for place in [beside, elsewhere] {
        let Ok(mut file) = create_private(&place) else {
            continue;
        };
        if file.write_all(bytes).and_then(|_| file.sync_all()).is_ok() {
            if let Some((uid, gid)) = owner {
                let _ = std::os::unix::fs::fchown(&file, Some(uid), Some(gid));
            }
            return Ok(place);
        }
        let _ = std::fs::remove_file(&place);
    }
    anyhow::bail!("nowhere could be written to keep your version")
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
/// file, keeping its permissions and, when root writes it, its owner. Where a
/// rename cannot replace it (a bind-mounted file), writes it in place instead.
#[cfg(unix)]
fn write_in_place(target: &std::path::Path, bytes: &[u8]) -> anyhow::Result<()> {
    use anyhow::Context;
    use std::io::Write;
    use std::os::unix::fs::MetadataExt;

    let existing = std::fs::metadata(target).ok();
    let temp = temp_beside(target, "save");
    let renamed = (|| -> anyhow::Result<()> {
        let mut file = create_private(&temp).with_context(|| {
            format!(
                "cannot write in {}",
                temp.parent().unwrap_or(target).display()
            )
        })?;
        file.write_all(bytes)?;
        file.sync_all()?;
        if let Some(meta) = &existing {
            file.set_permissions(meta.permissions())?;
            if meta.uid() != file.metadata()?.uid() || meta.gid() != file.metadata()?.gid() {
                std::os::unix::fs::fchown(&file, Some(meta.uid()), Some(meta.gid()))?;
            }
        } else {
            // A new file gets what any other new file here would: 0666
            // less the umask, never a fixed mode.
            use std::os::unix::fs::PermissionsExt;
            file.set_permissions(std::fs::Permissions::from_mode(0o666 & !current_umask()))?;
        }
        std::fs::rename(&temp, target)
            .with_context(|| format!("cannot replace {}", target.display()))?;
        Ok(())
    })();
    let Err(rename_err) = renamed else {
        return Ok(());
    };
    let _ = std::fs::remove_file(&temp);
    if existing.is_none() {
        return Err(rename_err);
    }
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .truncate(true)
        .open(target)
        .map_err(|e| anyhow::anyhow!("{rename_err:#}; writing in place also failed: {e}"))?;
    file.write_all(bytes)?;
    file.sync_all()?;
    Ok(())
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
        write_in_place(&fresh, b"x").unwrap();
        assert_eq!(
            std::fs::metadata(&fresh).unwrap().permissions().mode() & 0o777,
            0o666 & !current_umask()
        );
        assert_eq!(fresh.file_name().unwrap(), "new.txt");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
