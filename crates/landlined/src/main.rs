// The harness feature bypasses auth for local dev; refuse to build it optimized
// so it can never ride into a release binary by accident.
#[cfg(all(feature = "harness", not(debug_assertions)))]
compile_error!("the `harness` feature is dev-only; build it without --release");

mod api;
mod attention;
mod auth;
mod config;
mod doctor;
mod edit;
mod files;
mod install;
mod pair;
mod power;
mod pty;
mod ring;
mod server;
mod session;
mod setup;
mod status;
mod tailscale;

use anyhow::{Context, Result};
use clap::{Parser, Subcommand};

#[derive(Parser)]
#[command(
    name = "landlined",
    version,
    about = "Landline host daemon: your terminal, on your tailnet"
)]
struct Cli {
    #[command(subcommand)]
    cmd: Cmd,
}

#[derive(Subcommand)]
enum Cmd {
    /// Run the daemon in the foreground
    Serve,
    /// Install the service unit for this platform (launchd / systemd / scheduled task)
    Install,
    /// Remove the service unit
    Uninstall,
    /// Show daemon and tailscale health
    Status,
    /// Diagnose connectivity: tailscaled, MagicDNS, HTTPS certs, serve mapping, listener
    Doctor,
    /// Show the code the phone scans to add this machine
    Qr,
    /// Manage detached sessions
    Sessions {
        #[command(subcommand)]
        cmd: SessionsCmd,
    },
    /// Offer a file to the phone, so the app can fetch it
    ///
    /// The path is registered, not copied: the file stays where it is and is
    /// read when the phone asks for it. Offers expire, and withdrawing one
    /// never deletes the file.
    Send {
        /// File to offer
        path: String,
    },
    /// Edit one text file on the phone, then save it back here
    ///
    /// Blocks until the phone saves or cancels. Exits 1 when cancelled, so it
    /// works as $EDITOR. Works under sudo: this command writes the file, the
    /// daemon only carries the text. UTF-8, up to 1 MiB.
    Edit {
        /// File to edit; created on save if it does not exist
        path: String,
    },
    /// Allow a tailnet login to connect (defaults to this machine's owner)
    Allow {
        /// Login to allow, e.g. you@example.com
        login: Option<String>,
    },
    /// Print the config file path
    ConfigPath,
    /// Set or clear the unlock secret (argon2id hashed into the config)
    SetUnlock {
        /// Remove the unlock secret instead of setting one
        #[arg(long)]
        clear: bool,
    },
}

#[derive(Subcommand)]
enum SessionsCmd {
    List,
    Kill { id: String },
}

fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "landlined=info".into()),
        )
        .init();
    let cli = Cli::parse();
    match cli.cmd {
        Cmd::Serve => {
            let cfg = config::Config::load()?;
            tokio::runtime::Runtime::new()?.block_on(server::run(cfg))
        }
        Cmd::Install => install::install(),
        Cmd::Allow { login } => setup::allow(login),
        Cmd::Uninstall => install::uninstall(),
        Cmd::Status => {
            let cfg = config::Config::load()?;
            doctor::status(&cfg)
        }
        Cmd::Doctor => {
            let cfg = config::Config::load()?;
            doctor::run(&cfg)
        }
        Cmd::Qr => doctor::qr(),
        Cmd::Sessions { cmd } => {
            let op = match cmd {
                SessionsCmd::List => r#"{"op":"list"}"#.to_string(),
                SessionsCmd::Kill { id } => format!(r#"{{"op":"kill","id":"{id}"}}"#),
            };
            let resp = admin_request(&op)?;
            println!("{resp}");
            Ok(())
        }
        Cmd::Send { path } => {
            // Absolute here rather than in the daemon: a relative path means
            // "relative to the shell that typed it", and the daemon's working
            // directory under launchd or systemd is `/`.
            let absolute =
                std::fs::canonicalize(&path).with_context(|| format!("cannot read {path}"))?;
            let op = serde_json::json!({
                "op": "offer",
                "path": absolute.to_string_lossy(),
            })
            .to_string();
            let resp = admin_request(&op)?;
            let parsed: serde_json::Value = serde_json::from_str(&resp)
                .with_context(|| format!("unexpected daemon response: {resp}"))?;
            if let Some(message) = parsed.get("error").and_then(|e| e.as_str()) {
                anyhow::bail!("{message}");
            }
            let name = absolute
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_else(|| path.clone());
            println!("offered {name}; open Landline on your phone to fetch it");
            Ok(())
        }
        Cmd::Edit { path } => edit::run(&path),
        Cmd::ConfigPath => {
            println!("{}", config::config_path()?.display());
            Ok(())
        }
        Cmd::SetUnlock { clear } => set_unlock(clear),
    }
}

/// One-line JSON request/response over the daemon's admin unix socket.
#[cfg(unix)]
pub(crate) fn admin_request(op: &str) -> Result<String> {
    use std::io::{BufRead, BufReader, Write};
    let path = admin_socket_for_caller()?;
    let mut stream = std::os::unix::net::UnixStream::connect(&path).map_err(|e| {
        anyhow::anyhow!(
            "cannot reach daemon at {} ({e}); is `landlined serve` running?",
            path.display()
        )
    })?;
    stream.write_all(op.as_bytes())?;
    stream.write_all(b"\n")?;
    let mut line = String::new();
    BufReader::new(stream).read_line(&mut line)?;
    Ok(line.trim_end().to_string())
}

/// The daemon's socket, also from under `sudo`: where sudo resets `HOME` (Linux),
/// the config directory resolves to root's, and the daemon is not there.
#[cfg(unix)]
fn admin_socket_for_caller() -> Result<std::path::PathBuf> {
    let own = server::admin_socket_path()?;
    if own.exists() {
        return Ok(own);
    }
    if let Ok(user) = std::env::var("SUDO_USER") {
        if !user.is_empty() && !user.contains('/') {
            let candidate = if cfg!(target_os = "macos") {
                std::path::PathBuf::from(format!(
                    "/Users/{user}/Library/Application Support/landline/admin.sock"
                ))
            } else {
                std::path::PathBuf::from(format!("/home/{user}/.config/landline/admin.sock"))
            };
            if candidate.exists() {
                return Ok(candidate);
            }
        }
    }
    Ok(own)
}

#[cfg(windows)]
pub(crate) fn admin_request(_op: &str) -> Result<String> {
    anyhow::bail!("`sessions` and `send` need the admin socket, which is not on Windows yet")
}

fn set_unlock(clear: bool) -> Result<()> {
    use argon2::password_hash::{rand_core::OsRng, PasswordHasher, SaltString};
    let mut cfg = config::Config::load()?;
    if clear {
        cfg.unlock_hash = String::new();
        cfg.save()?;
        println!("unlock secret cleared");
        return Ok(());
    }
    let secret = rpassword::prompt_password("new unlock secret: ")?;
    let again = rpassword::prompt_password("repeat: ")?;
    anyhow::ensure!(secret == again, "secrets do not match");
    anyhow::ensure!(secret.len() >= 6, "use at least 6 characters");
    let salt = SaltString::generate(&mut OsRng);
    cfg.unlock_hash = argon2::Argon2::default()
        .hash_password(secret.as_bytes(), &salt)
        .map_err(|e| anyhow::anyhow!("hash failed: {e}"))?
        .to_string();
    cfg.save()?;
    println!("unlock secret set");
    Ok(())
}
