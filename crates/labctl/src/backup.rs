use anyhow::{bail, Context, Result};
use clap::Subcommand;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

pub const DEFAULT_STAMP_PATH: &str = "/var/lib/labctl/last-backup";

#[derive(Subcommand)]
pub enum BackupAction {
    /// Run rustic backup for /srv/files and /srv/apps
    Run,
}

pub fn build_rustic_args(rustic_config: &Path, files_dir: &Path, apps_dir: &Path) -> Vec<String> {
    vec![
        "-P".to_string(),
        rustic_config.to_string_lossy().to_string(),
        "backup".to_string(),
        files_dir.to_string_lossy().to_string(),
        apps_dir.to_string_lossy().to_string(),
    ]
}

pub fn write_backup_stamp(stamp_path: &Path, epoch_secs: u64) -> Result<()> {
    if let Some(parent) = stamp_path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("creating {}", parent.display()))?;
    }
    fs::write(stamp_path, format!("{epoch_secs}\n"))
        .with_context(|| format!("writing backup stamp {}", stamp_path.display()))
}

pub fn read_backup_age_hours(stamp_path: &Path, now_epoch_secs: u64) -> Option<f64> {
    let raw = fs::read_to_string(stamp_path).ok()?;
    let ts: u64 = raw.trim().parse().ok()?;
    let diff = now_epoch_secs.saturating_sub(ts);
    Some(diff as f64 / 3600.0)
}

pub fn run(rustic_config: &Path, files_dir: &Path, apps_dir: &Path, action: BackupAction) -> Result<()> {
    match action {
        BackupAction::Run => {
            if !rustic_config.is_file() {
                bail!(
                    "rustic config not found at {} (copy config/rustic/rustic.toml.example there first)",
                    rustic_config.display()
                );
            }

            let args = build_rustic_args(rustic_config, files_dir, apps_dir);
            let status = Command::new("rustic")
                .args(&args)
                .status()
                .context("failed to execute rustic")?;

            if !status.success() {
                bail!("rustic backup failed with status {status}");
            }

            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs();
            if let Err(e) = write_backup_stamp(Path::new(DEFAULT_STAMP_PATH), now) {
                eprintln!("warning: backup succeeded but could not write stamp: {e:#}");
            }
            println!("Backup completed successfully.");
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_build_rustic_args() {
        let args = build_rustic_args(
            Path::new("/etc/rustic/rustic.toml"),
            Path::new("/srv/files"),
            Path::new("/srv/apps"),
        );
        assert_eq!(
            args,
            vec![
                "-P",
                "/etc/rustic/rustic.toml",
                "backup",
                "/srv/files",
                "/srv/apps"
            ]
        );
    }

    #[test]
    fn test_backup_stamp_roundtrip() {
        let stamp = std::env::temp_dir().join("labctl-stamp-test");
        write_backup_stamp(&stamp, 1_000_000).unwrap();
        let age = read_backup_age_hours(&stamp, 1_007_200).unwrap();
        assert!((age - 2.0).abs() < 1e-6);
        let _ = fs::remove_file(&stamp);
    }
}
