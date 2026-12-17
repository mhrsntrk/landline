//! Finding the `tailscale` command.
//!
//! The Tailscale app for macOS does not put `tailscale` on the PATH unless
//! someone asks it to, so a Mac with Tailscale installed, signed in and running
//! used to fail every check that shells out to it. The same CLI is inside the
//! app bundle, so that is the fallback.

use std::path::{Path, PathBuf};
use std::process::Command;

const PROGRAM: &str = "tailscale";

/// The CLI inside the macOS app, App Store and standalone builds alike.
const MAC_APP_CLI: &str = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";

/// A `tailscale` command, wherever it lives on this machine.
pub fn command() -> Command {
    match bundled() {
        Some(path) => {
            let mut cmd = Command::new(path);
            // The bundle's binary is also the GUI. Without a terminal in the
            // environment it tries to open that instead of acting as a CLI.
            cmd.env("TAILSCALE_BE_CLI", "1");
            cmd
        }
        None => Command::new(PROGRAM),
    }
}

/// The word to print in a command the user is meant to paste. `tailscale` on
/// most machines, the full path where that would be "command not found".
pub fn printable() -> String {
    bundled().map_or_else(|| PROGRAM.to_string(), |path| path.display().to_string())
}

/// The same for this program: `install.sh` can put it in a directory the shell
/// does not search yet, where a bare `landlined` would not be found.
pub fn printable_self() -> String {
    let path = std::env::var_os("PATH").unwrap_or_default();
    let on_path = std::env::split_paths(&path).any(|dir| dir.join("landlined").is_file());
    match std::env::current_exe() {
        Ok(exe) if !on_path && !cfg!(windows) => exe.display().to_string(),
        _ => "landlined".to_string(),
    }
}

/// The bundled CLI, only when the PATH has none.
fn bundled() -> Option<PathBuf> {
    if !cfg!(target_os = "macos") {
        return None;
    }
    let path = std::env::var_os("PATH").unwrap_or_default();
    fallback(std::env::split_paths(&path), Path::new(MAC_APP_CLI))
}

fn fallback(mut path_dirs: impl Iterator<Item = PathBuf>, bundle: &Path) -> Option<PathBuf> {
    let on_path = path_dirs.any(|dir| dir.join(PROGRAM).is_file());
    (!on_path && bundle.is_file()).then(|| bundle.to_path_buf())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("landline-ts-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn the_path_wins_over_the_bundle() {
        let dir = scratch("path");
        std::fs::write(dir.join(PROGRAM), b"").unwrap();
        let bundle = dir.join("bundle-cli");
        std::fs::write(&bundle, b"").unwrap();
        assert_eq!(fallback([dir.clone()].into_iter(), &bundle), None);
        std::fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn the_bundle_is_used_when_the_path_has_none() {
        let dir = scratch("bundle");
        let bundle = dir.join("bundle-cli");
        std::fs::write(&bundle, b"").unwrap();
        assert_eq!(
            fallback([dir.join("empty")].into_iter(), &bundle),
            Some(bundle.clone())
        );
        std::fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn neither_leaves_the_plain_name_to_fail_honestly() {
        let dir = scratch("neither");
        assert_eq!(
            fallback([dir.clone()].into_iter(), &dir.join("missing")),
            None
        );
        std::fs::remove_dir_all(dir).ok();
    }
}
