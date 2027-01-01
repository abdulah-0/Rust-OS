mod app;
mod backup;
mod doctor;
mod status;

use anyhow::Result;
use clap::{Parser, Subcommand};
use std::path::PathBuf;
use std::process::ExitCode;

#[derive(Parser)]
#[command(name = "labctl", version, about = "Home lab server management CLI")]
struct Cli {
    /// Directory containing Docker Compose app folders
    #[arg(long, global = true, default_value = "/srv/apps")]
    apps_dir: PathBuf,

    /// Directory containing shared user files
    #[arg(long, global = true, default_value = "/srv/files")]
    files_dir: PathBuf,

    /// Path to rustic config file
    #[arg(long, global = true, default_value = "/etc/rustic/rustic.toml")]
    rustic_config: PathBuf,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Show RAM, swap, disk space, temperature, and containers
    Status {
        /// Output as JSON
        #[arg(long)]
        json: bool,
    },
    /// Manage Docker Compose apps in /srv/apps
    App {
        #[command(subcommand)]
        action: app::AppAction,
    },
    /// Run backups via rustic
    Backup {
        #[command(subcommand)]
        action: backup::BackupAction,
    },
    /// Check services, disk health, and last backup age
    Doctor,
}

fn run() -> Result<()> {
    let cli = Cli::parse();

    match cli.command {
        Commands::Status { json } => status::run(json),
        Commands::App { action } => app::run(&cli.apps_dir, action),
        Commands::Backup { action } => backup::run(&cli.rustic_config, &cli.files_dir, &cli.apps_dir, action),
        Commands::Doctor => doctor::run(&cli.rustic_config),
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("error: {err:#}");
            ExitCode::FAILURE
        }
    }
}
