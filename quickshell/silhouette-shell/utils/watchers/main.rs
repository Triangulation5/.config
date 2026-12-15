mod curl;
mod dbus;
mod emoji;
mod fs_watch;
mod hypr;
mod net;
mod system;
mod thumbs;

use std::{env, os::unix::process::parent_id};

const PR_SET_PDEATHSIG: i32 = 1;
const SIGTERM: usize = 15;

extern "C" {
    fn prctl(option: i32, arg2: usize, arg3: usize, arg4: usize, arg5: usize) -> i32;
    fn getppid() -> i32;
    fn malloc_trim(pad: usize) -> i32;
}

/// Long-running watcher modes allocate a little per poll forever; without
/// this, glibc keeps every freed page in the arena and RSS never settles.
/// A detached trimmer thread returns them to the OS every minute.
fn spawn_malloc_trimmer() {
    std::thread::Builder::new()
        .name("malloc-trim".to_string())
        .stack_size(64 * 1024)
        .spawn(|| loop {
            std::thread::sleep(std::time::Duration::from_secs(60));
            unsafe {
                malloc_trim(0);
            }
        })
        .ok();
}

fn bind_to_parent(expected_parent: Option<u32>) -> std::io::Result<bool> {
    let parent = expected_parent.unwrap_or_else(parent_id);
    let result = unsafe { prctl(PR_SET_PDEATHSIG, SIGTERM, 0, 0, 0) };
    if result != 0 {
        return Err(std::io::Error::last_os_error());
    }
    Ok(unsafe { getppid() as u32 } == parent)
}

fn parse_owner_pid(args: &[String]) -> Result<Option<u32>, String> {
    let Some(index) = args.iter().position(|arg| arg == "--owner-pid") else {
        return Ok(None);
    };
    let value = args
        .get(index + 1)
        .ok_or_else(|| "--owner-pid requires a process ID".to_string())?;
    let pid = value
        .parse::<u32>()
        .map_err(|error| format!("invalid --owner-pid value: {error}"))?;
    if pid == 0 {
        return Err("--owner-pid must be a positive process ID".to_string());
    }
    Ok(Some(pid))
}

pub(crate) fn parse_u64_flag(args: &[String], flag: &str, default: u64) -> u64 {
    let mut i = 0;
    while i + 1 < args.len() {
        if args[i] == flag {
            if let Ok(v) = args[i + 1].parse::<u64>() {
                return v;
            }
        }
        i += 1;
    }
    default
}

pub(crate) fn parse_str_flag<'a>(args: &'a [String], flag: &str) -> Option<&'a str> {
    let mut i = 0;
    while i + 1 < args.len() {
        if args[i] == flag {
            return Some(args[i + 1].as_str());
        }
        i += 1;
    }
    None
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!(
            "Usage: silhouette_watchers <backlight-watch|hypr-barlayout|hypr-fullscreen|hypr-workspacerules|downloads-probe|stat-watch|file-wait|proc-watch> [args]"
        );
        std::process::exit(2);
    }
    if matches!(
        args[1].as_str(),
        "backlight-watch"
            | "hypr-barlayout"
            | "hypr-fullscreen"
            | "hypr-workspacerules"
            | "stat-watch"
            | "file-wait"
            | "proc-watch"
            | "logind-watch"
    ) {
        let expected_parent = match parse_owner_pid(&args[2..]) {
            Ok(pid) => pid,
            Err(error) => {
                eprintln!("watcher: {error}");
                std::process::exit(2);
            }
        };
        spawn_malloc_trimmer();
        match bind_to_parent(expected_parent) {
            Ok(true) => {}
            Ok(false) => return,
            Err(error) => {
                eprintln!("watcher: failed to bind to parent lifetime: {error}");
                std::process::exit(1);
            }
        }
    }
    match args[1].as_str() {
        "backlight-watch" => fs_watch::cmd_backlight_watch(),
        "hypr-barlayout" => hypr::cmd_hypr_barlayout(&args[2..]),
        "hypr-fullscreen" => hypr::cmd_hypr_fullscreen(),
        "hypr-workspacerules" => hypr::cmd_hypr_workspacerules(),
        "downloads-probe" => fs_watch::cmd_downloads_probe(),
        "stat-watch" => fs_watch::cmd_stat_watch(&args[2..]),
        "file-wait" => fs_watch::cmd_file_wait(&args[2..]),
        "proc-watch" => fs_watch::cmd_proc_watch(&args[2..]),
        "logind-watch" => dbus::cmd_logind_watch(),
        "net-speedtest" => net::cmd_net_speedtest(&args[2..]),
        "net-geolocate" => net::cmd_net_geolocate(),
        "net-fetch" => net::cmd_net_fetch(&args[2..]),
        "thumbs-walls" => thumbs::cmd_thumbs_walls(&args[2..]),
        "thumbs-cliphist" => thumbs::cmd_thumbs_cliphist(&args[2..]),
        "thumbs-rec" => thumbs::cmd_thumbs_rec(&args[2..]),
        "hotspot-state" => system::cmd_hotspot_state(&args[2..]),
        "hypr-slurp" => hypr::cmd_hypr_slurp(),
        "emoji-match" => emoji::cmd_emoji_match(&args[2..]),
        "net-local-ip" => net::cmd_net_local_ip(),
        "cursor-themes" => system::cmd_cursor_themes(),
        "clip-copy" => system::cmd_clip_copy(&args[2..]),
        "clip-delete" => system::cmd_clip_delete(&args[2..]),
        "write-file" => system::cmd_write_file(&args[2..]),
        other => {
            eprintln!("Unknown subcommand: {}", other);
            std::process::exit(2);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::parse_owner_pid;

    #[test]
    fn parses_shell_owner_pid() {
        let args = vec!["--owner-pid".to_string(), "1234".to_string()];
        assert_eq!(parse_owner_pid(&args).unwrap(), Some(1234));
    }

    #[test]
    fn rejects_missing_or_invalid_shell_owner_pid() {
        let missing = vec!["--owner-pid".to_string()];
        assert!(parse_owner_pid(&missing).is_err());

        let invalid = vec!["--owner-pid".to_string(), "shell".to_string()];
        assert!(parse_owner_pid(&invalid).is_err());

        let zero = vec!["--owner-pid".to_string(), "0".to_string()];
        assert!(parse_owner_pid(&zero).is_err());
    }
}
