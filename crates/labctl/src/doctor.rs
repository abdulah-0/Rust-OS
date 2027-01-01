use crate::backup::{read_backup_age_hours, DEFAULT_STAMP_PATH};
use crate::status::calc_used_percent;
use anyhow::{bail, Result};
use std::path::Path;
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};
use sysinfo::Disks;

const MAX_DISK_USED_PERCENT: f64 = 90.0;
const MAX_BACKUP_AGE_HOURS: f64 = 24.0 * 7.0;

#[derive(Debug, PartialEq, Eq)]
pub enum CheckState {
    Pass,
    Fail,
}

pub fn evaluate_disk_usage(used_percent: f64) -> CheckState {
    if used_percent <= MAX_DISK_USED_PERCENT {
        CheckState::Pass
    } else {
        CheckState::Fail
    }
}

pub fn evaluate_backup_age(age_hours: Option<f64>) -> CheckState {
    match age_hours {
        Some(h) if h <= MAX_BACKUP_AGE_HOURS => CheckState::Pass,
        _ => CheckState::Fail,
    }
}

fn check_service(name: &str) -> bool {
    Command::new("systemctl")
        .args(["is-active", "--quiet", name])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

pub fn run(rustic_config: &Path) -> Result<()> {
    let mut failures = 0usize;

    println!("=== Services ===");
    for svc in ["docker", "zramswap", "ssh", "unattended-upgrades"] {
        if check_service(svc) {
            println!("[PASS] service {svc} is active");
        } else {
            println!("[FAIL] service {svc} is not active");
            failures += 1;
        }
    }

    println!("\n=== Disk Health ===");
    let disks = Disks::new_with_refreshed_list();
    if let Some(root) = disks.iter().find(|d| d.mount_point() == Path::new("/")) {
        let pct = calc_used_percent(root.total_space(), root.available_space());
        if evaluate_disk_usage(pct) == CheckState::Pass {
            println!("[PASS] root filesystem usage is {pct:.1}%");
        } else {
            println!("[FAIL] root filesystem usage is {pct:.1}% (> {MAX_DISK_USED_PERCENT:.0}%)");
            failures += 1;
        }
    } else {
        println!("[WARN] root filesystem '/' not found in sysinfo disk list");
    }

    println!("\n=== Backups ===");
    if rustic_config.is_file() {
        println!("[PASS] rustic config present at {}", rustic_config.display());
    } else {
        println!("[FAIL] rustic config missing at {}", rustic_config.display());
        failures += 1;
    }

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let age = read_backup_age_hours(Path::new(DEFAULT_STAMP_PATH), now);
    match age {
        Some(h) if evaluate_backup_age(Some(h)) == CheckState::Pass => {
            println!("[PASS] last backup was {h:.1} hours ago");
        }
        Some(h) => {
            println!("[FAIL] last backup was {h:.1} hours ago (> {MAX_BACKUP_AGE_HOURS:.0}h)");
            failures += 1;
        }
        None => {
            println!("[FAIL] no completed backup recorded at {DEFAULT_STAMP_PATH}");
            failures += 1;
        }
    }

    if failures > 0 {
        bail!("doctor reported {failures} failure(s)");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_evaluate_disk_usage() {
        assert_eq!(evaluate_disk_usage(50.0), CheckState::Pass);
        assert_eq!(evaluate_disk_usage(95.0), CheckState::Fail);
    }

    #[test]
    fn test_evaluate_backup_age() {
        assert_eq!(evaluate_backup_age(Some(12.0)), CheckState::Pass);
        assert_eq!(evaluate_backup_age(Some(200.0)), CheckState::Fail);
        assert_eq!(evaluate_backup_age(None), CheckState::Fail);
    }
}
