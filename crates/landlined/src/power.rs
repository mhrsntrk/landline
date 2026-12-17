//! Whether this machine falls asleep by itself, which is the commonest reason a
//! phone finds it gone. Read only: Landline never changes power settings.

/// Minutes of idle before this machine sleeps on mains power, `Some(0)` when it
/// never does, `None` when that cannot be told here.
pub fn idle_sleep_minutes() -> Option<u32> {
    #[cfg(target_os = "macos")]
    {
        let out = std::process::Command::new("pmset")
            .args(["-g", "custom"])
            .output()
            .ok()?;
        mac_ac_sleep(&String::from_utf8_lossy(&out.stdout))
    }
    #[cfg(not(target_os = "macos"))]
    {
        None
    }
}

/// The `sleep` value under `AC Power:` in `pmset -g custom`.
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
fn mac_ac_sleep(pmset: &str) -> Option<u32> {
    let mut on_ac = false;
    for line in pmset.lines() {
        if !line.starts_with(' ') {
            on_ac = line.trim_end_matches(':').trim() == "AC Power";
            continue;
        }
        let mut words = line.split_whitespace();
        if on_ac && words.next() == Some("sleep") {
            return words.next()?.parse().ok();
        }
    }
    None
}

/// For `doctor`: `Ok` when sleep is no problem or unknown, `Err` with the fix
/// when this machine will drop off. A warning, never a failed check.
pub fn sleep_check() -> Result<String, String> {
    match idle_sleep_minutes() {
        Some(minutes) if minutes > 0 => Err(format!(
            "this Mac sleeps after {minutes} min idle, even on power, and Landline cannot reach it \
             asleep. To keep it awake while plugged in: sudo pmset -c sleep 0"
        )),
        Some(_) => Ok("stays awake on power".into()),
        None => Ok(String::new()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = "Battery Power:\n sleep                1\n displaysleep         5\nAC Power:\n Sleep On Power Button 1\n womp                 1\n sleep                10\n";

    #[test]
    fn reads_the_mains_value_not_the_battery_one() {
        assert_eq!(mac_ac_sleep(SAMPLE), Some(10));
        assert_eq!(
            mac_ac_sleep(&SAMPLE.replace("sleep                10", "sleep                0")),
            Some(0)
        );
        assert_eq!(mac_ac_sleep("Battery Power:\n sleep 1\n"), None);
        // "Sleep On Power Button" is not the sleep timer.
        assert_eq!(mac_ac_sleep("AC Power:\n Sleep On Power Button 1\n"), None);
    }
}
