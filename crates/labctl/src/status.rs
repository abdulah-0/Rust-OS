use anyhow::Result;
use serde::Serialize;
use std::process::Command;
use sysinfo::{Components, Disks, System};

#[derive(Debug, Serialize)]
pub struct MemoryInfo {
    pub total_mib: u64,
    pub used_mib: u64,
    pub swap_total_mib: u64,
    pub swap_used_mib: u64,
}

#[derive(Debug, Serialize)]
pub struct DiskInfo {
    pub mount: String,
    pub total_gib: f64,
    pub avail_gib: f64,
    pub used_percent: f64,
}

#[derive(Debug, Serialize)]
pub struct TempInfo {
    pub label: String,
    pub celsius: f32,
}

#[derive(Debug, Serialize, PartialEq, Eq)]
pub struct ContainerInfo {
    pub name: String,
    pub status: String,
    pub image: String,
}

#[derive(Debug, Serialize)]
pub struct StatusReport {
    pub memory: MemoryInfo,
    pub disks: Vec<DiskInfo>,
    pub temperatures: Vec<TempInfo>,
    pub containers: Vec<ContainerInfo>,
    pub docker_error: Option<String>,
}

pub fn bytes_to_mib(bytes: u64) -> u64 {
    bytes / (1024 * 1024)
}

pub fn bytes_to_gib(bytes: u64) -> f64 {
    bytes as f64 / (1024.0 * 1024.0 * 1024.0)
}

pub fn calc_used_percent(total: u64, avail: u64) -> f64 {
    if total == 0 {
        return 0.0;
    }
    let used = total.saturating_sub(avail);
    (used as f64 / total as f64) * 100.0
}

pub fn parse_docker_ps(stdout: &str) -> Vec<ContainerInfo> {
    stdout
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|line| {
            let parts: Vec<&str> = line.split('\t').collect();
            if parts.len() >= 3 {
                Some(ContainerInfo {
                    name: parts[0].trim().to_string(),
                    status: parts[1].trim().to_string(),
                    image: parts[2].trim().to_string(),
                })
            } else {
                None
            }
        })
        .collect()
}

fn collect_containers() -> (Vec<ContainerInfo>, Option<String>) {
    let output = Command::new("docker")
        .args(["ps", "--format", "{{.Names}}\t{{.Status}}\t{{.Image}}"])
        .output();

    match output {
        Ok(out) if out.status.success() => {
            let text = String::from_utf8_lossy(&out.stdout);
            (parse_docker_ps(&text), None)
        }
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            (Vec::new(), Some(if err.is_empty() { "docker ps failed".to_string() } else { err }))
        }
        Err(e) => (Vec::new(), Some(format!("docker unavailable: {e}"))),
    }
}

pub fn collect_status() -> StatusReport {
    let mut sys = System::new_all();
    sys.refresh_memory();

    let memory = MemoryInfo {
        total_mib: bytes_to_mib(sys.total_memory()),
        used_mib: bytes_to_mib(sys.used_memory()),
        swap_total_mib: bytes_to_mib(sys.total_swap()),
        swap_used_mib: bytes_to_mib(sys.used_swap()),
    };

    let disks_list = Disks::new_with_refreshed_list();
    let disks = disks_list
        .iter()
        .map(|d| {
            let total = d.total_space();
            let avail = d.available_space();
            DiskInfo {
                mount: d.mount_point().to_string_lossy().to_string(),
                total_gib: bytes_to_gib(total),
                avail_gib: bytes_to_gib(avail),
                used_percent: calc_used_percent(total, avail),
            }
        })
        .collect();

    let components = Components::new_with_refreshed_list();
    let temperatures = components
        .iter()
        .filter_map(|c| {
            c.temperature().map(|temp| TempInfo {
                label: c.label().to_string(),
                celsius: temp,
            })
        })
        .collect();

    let (containers, docker_error) = collect_containers();

    StatusReport {
        memory,
        disks,
        temperatures,
        containers,
        docker_error,
    }
}

pub fn run(json: bool) -> Result<()> {
    let report = collect_status();
    if json {
        println!("{}", serde_json::to_string_pretty(&report)?);
        return Ok(());
    }

    println!("=== Memory ===");
    println!(
        "RAM : {} / {} MiB",
        report.memory.used_mib, report.memory.total_mib
    );
    println!(
        "Swap: {} / {} MiB",
        report.memory.swap_used_mib, report.memory.swap_total_mib
    );

    println!("\n=== Disks ===");
    for d in &report.disks {
        println!(
            "{:<16} {:>6.1} GiB free / {:>6.1} GiB total ({:.1}% used)",
            d.mount, d.avail_gib, d.total_gib, d.used_percent
        );
    }

    println!("\n=== Temperatures ===");
    if report.temperatures.is_empty() {
        println!("(no thermal sensors reported)");
    } else {
        for t in &report.temperatures {
            println!("{:<24} {:.1} °C", t.label, t.celsius);
        }
    }

    println!("\n=== Containers ===");
    if let Some(err) = &report.docker_error {
        println!("(docker: {err})");
    } else if report.containers.is_empty() {
        println!("(no running containers)");
    } else {
        for c in &report.containers {
            println!("{:<20} {:<24} {}", c.name, c.status, c.image);
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_byte_conversions() {
        assert_eq!(bytes_to_mib(1024 * 1024 * 512), 512);
        assert!((bytes_to_gib(1024 * 1024 * 1024 * 2) - 2.0).abs() < 1e-6);
    }

    #[test]
    fn test_used_percent() {
        assert!((calc_used_percent(100, 25) - 75.0).abs() < 1e-6);
        assert_eq!(calc_used_percent(0, 0), 0.0);
    }

    #[test]
    fn test_parse_docker_ps() {
        let raw = "dufs\tUp 2 hours\tsigoden/dufs:v0.49.0\n\n";
        let parsed = parse_docker_ps(raw);
        assert_eq!(
            parsed,
            vec![ContainerInfo {
                name: "dufs".to_string(),
                status: "Up 2 hours".to_string(),
                image: "sigoden/dufs:v0.49.0".to_string(),
            }]
        );
    }
}
