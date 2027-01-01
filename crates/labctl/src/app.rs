use anyhow::{bail, Context, Result};
use clap::Subcommand;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Subcommand)]
pub enum AppAction {
    /// List apps discovered in /srv/apps
    List,
    /// Start an app with `docker compose up -d`
    Up { name: String },
    /// Stop an app with `docker compose down`
    Down { name: String },
    /// Show logs for an app
    Logs {
        name: String,
        #[arg(long, default_value_t = 100)]
        tail: usize,
        #[arg(short, long)]
        follow: bool,
    },
}

#[derive(Debug, PartialEq, Eq)]
pub struct AppEntry {
    pub name: String,
    pub compose_file: PathBuf,
}

pub fn validate_app_name(name: &str) -> Result<()> {
    if name.is_empty()
        || name == "."
        || name == ".."
        || name.contains('/')
        || name.contains('\\')
    {
        bail!("invalid app name: {name}");
    }
    Ok(())
}

pub fn find_compose_file(app_dir: &Path) -> Option<PathBuf> {
    for candidate in ["compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml"] {
        let p = app_dir.join(candidate);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

pub fn discover_apps(apps_dir: &Path) -> Result<Vec<AppEntry>> {
    if !apps_dir.exists() {
        return Ok(Vec::new());
    }
    let mut apps = Vec::new();
    for entry in fs::read_dir(apps_dir)
        .with_context(|| format!("reading apps directory {}", apps_dir.display()))?
    {
        let entry = entry?;
        let path = entry.path();
        if path.is_dir() {
            if let Some(compose_file) = find_compose_file(&path) {
                let name = entry.file_name().to_string_lossy().to_string();
                apps.push(AppEntry { name, compose_file });
            }
        }
    }
    apps.sort_by(|a, b| a.name.cmp(&b.name));
    Ok(apps)
}

fn resolve_app(apps_dir: &Path, name: &str) -> Result<PathBuf> {
    validate_app_name(name)?;
    let dir = apps_dir.join(name);
    find_compose_file(&dir).with_context(|| {
        format!(
            "no compose.yaml or docker-compose.yml found in {}",
            dir.display()
        )
    })
}

fn run_compose(compose_file: &Path, args: &[&str]) -> Result<()> {
    let status = Command::new("docker")
        .arg("compose")
        .arg("-f")
        .arg(compose_file)
        .args(args)
        .status()
        .with_context(|| format!("failed to execute docker compose for {}", compose_file.display()))?;

    if !status.success() {
        bail!("docker compose exited with status {status}");
    }
    Ok(())
}

pub fn run(apps_dir: &Path, action: AppAction) -> Result<()> {
    match action {
        AppAction::List => {
            let apps = discover_apps(apps_dir)?;
            if apps.is_empty() {
                println!("No apps found in {}", apps_dir.display());
            } else {
                for app in apps {
                    println!("{:<20} {}", app.name, app.compose_file.display());
                }
            }
            Ok(())
        }
        AppAction::Up { name } => {
            let compose = resolve_app(apps_dir, &name)?;
            run_compose(&compose, &["up", "-d"])
        }
        AppAction::Down { name } => {
            let compose = resolve_app(apps_dir, &name)?;
            run_compose(&compose, &["down"])
        }
        AppAction::Logs { name, tail, follow } => {
            let compose = resolve_app(apps_dir, &name)?;
            let tail_str = tail.to_string();
            let mut args = vec!["logs", "--tail", &tail_str];
            if follow {
                args.push("-f");
            }
            run_compose(&compose, &args)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("labctl-test-{label}-{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_validate_app_name() {
        assert!(validate_app_name("files").is_ok());
        assert!(validate_app_name("../etc").is_err());
        assert!(validate_app_name("a/b").is_err());
        assert!(validate_app_name("").is_err());
    }

    #[test]
    fn test_discover_apps() {
        let root = temp_dir("apps");
        let files_dir = root.join("files");
        let empty_dir = root.join("ignored");
        fs::create_dir_all(&files_dir).unwrap();
        fs::create_dir_all(&empty_dir).unwrap();
        fs::write(files_dir.join("compose.yaml"), "services: {}\n").unwrap();

        let apps = discover_apps(&root).unwrap();
        assert_eq!(apps.len(), 1);
        assert_eq!(apps[0].name, "files");

        fs::remove_dir_all(&root).unwrap();
    }
}
