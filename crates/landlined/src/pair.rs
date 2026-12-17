//! The code the phone scans, so nobody types a ts.net name.
//!
//! It carries a name and nothing else. Scanning it grants nothing: the daemon
//! still checks the tailnet login, and the unlock secret if one is set.

use std::io::IsTerminal as _;

use qrcode::{types::QrError, Color, EcLevel, QrCode};

/// The link the app registers. `SetupLink.swift` is the other half.
pub fn link(name: &str) -> String {
    format!("landline://add?host={name}")
}

/// Print the code, then the address for anyone who cannot scan it.
pub fn print(name: &str) {
    match render(&link(name), std::io::stdout().is_terminal()) {
        Ok(code) => {
            println!("Scan this with Landline on your phone:");
            println!();
            println!("{code}");
            println!("Or type this address:");
        }
        Err(_) => println!("In Landline on your phone, type this address:"),
    }
    println!();
    println!("    {name}");
    println!();
}

/// Two modules per character cell, with the quiet zone a scanner needs.
///
/// On a terminal the colours are forced to black on white: left to the theme,
/// a dark one prints the code inverted. Piped output has no colours to force,
/// so it is drawn for a dark background, which is where it is most often read.
fn render(text: &str, colour: bool) -> Result<String, QrError> {
    const QUIET: usize = 2;
    let code = QrCode::with_error_correction_level(text, EcLevel::L)?;
    let width = code.width();
    let side = width + QUIET * 2;
    let light = |x: usize, y: usize| {
        let inside = |v: usize| (QUIET..QUIET + width).contains(&v);
        !(inside(x) && inside(y)) || code[(x - QUIET, y - QUIET)] == Color::Light
    };
    let mut out = String::new();
    for y in (0..side).step_by(2) {
        out.push_str("  ");
        if colour {
            // Foreground white paints the light modules, background black the rest.
            // Numbers from the fixed 256 colour cube: every terminal in use has
            // them, and unlike the first 16 a theme does not repaint them.
            out.push_str("\x1b[38;5;231;48;5;16m");
        }
        for x in 0..side {
            // Below the last row of an odd-sided code is more quiet zone.
            out.push(match (light(x, y), y + 1 >= side || light(x, y + 1)) {
                (true, true) => '\u{2588}',
                (true, false) => '\u{2580}',
                (false, true) => '\u{2584}',
                (false, false) => ' ',
            });
        }
        if colour {
            out.push_str("\x1b[0m");
        }
        out.push('\n');
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_link_is_the_shape_the_app_reads() {
        assert_eq!(
            link("macbook.tail1234.ts.net"),
            "landline://add?host=macbook.tail1234.ts.net"
        );
    }

    #[test]
    fn every_row_is_the_same_width_and_the_edge_is_quiet() {
        let code = render(&link("macbook.tail1234.ts.net"), false).unwrap();
        let rows: Vec<Vec<char>> = code.lines().map(|l| l.chars().skip(2).collect()).collect();
        let side = rows[0].len();
        assert!(rows.iter().all(|row| row.len() == side));
        assert!(rows[0].iter().all(|c| *c == '\u{2588}'));
        assert!(rows
            .iter()
            .all(|row| row[..2] == ['\u{2588}'; 2] && row[side - 2..] == ['\u{2588}'; 2]));
        // Narrow enough for an 80 column window, even with a long name.
        let long = render(&link(&format!("{}.tail1234.ts.net", "a".repeat(40))), false).unwrap();
        assert!(long.lines().all(|l| l.chars().count() < 60));
    }

    #[test]
    fn piped_output_has_no_escapes() {
        assert!(!render("x", false).unwrap().contains('\x1b'));
        assert!(render("x", true).unwrap().contains('\x1b'));
    }
}
