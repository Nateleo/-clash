use std::collections::BTreeMap;
use std::process::{Command, Stdio};
use std::sync::Mutex;

use super::command::{self, ProxyCommand};
use super::{without_wininet_local, Target, PROXY_HOST};

const NETWORKSETUP: &str = "/usr/sbin/networksetup";

static ORIGINAL: Mutex<BTreeMap<String, Vec<ProxyCommand>>> = Mutex::new(BTreeMap::new());

pub fn start(target: &Target) -> bool {
    let mut original = ORIGINAL.lock().unwrap_or_else(|e| e.into_inner());
    let services = network_services();
    let mut success = !services.is_empty();
    for service in services {
        if let std::collections::btree_map::Entry::Vacant(entry) = original.entry(service.clone()) {
            let Some(settings) = read_settings(&service) else {
                success = false;
                continue;
            };
            entry.insert(settings);
        }
        success &= command::run_all(start_commands(&service, target), command::spawn);
    }
    success
}

pub fn stop() -> bool {
    let mut original = ORIGINAL.lock().unwrap_or_else(|e| e.into_inner());
    original.retain(|_, commands| {
        let mut failed = false;
        for command in commands.iter() {
            failed |= !command::spawn(command);
        }
        failed
    });
    original.is_empty()
}

fn read_settings(service: &str) -> Option<Vec<ProxyCommand>> {
    restore_commands(service, |option| {
        let output = Command::new(NETWORKSETUP)
            .args([option, service])
            .env("LC_ALL", "C")
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .ok()?;
        output
            .status
            .success()
            .then(|| String::from_utf8_lossy(&output.stdout).into_owned())
    })
}

fn field<'a>(text: &'a str, key: &str) -> Option<&'a str> {
    text.lines()
        .filter_map(|line| line.split_once(':'))
        .find_map(|(name, value)| (name.trim() == key).then_some(value.trim()))
}

fn switch(value: &str) -> Option<&'static str> {
    match value {
        "Yes" | "On" | "1" => Some("on"),
        "No" | "Off" | "0" => Some("off"),
        _ => None,
    }
}

fn restore_commands(
    service: &str,
    query: impl Fn(&str) -> Option<String>,
) -> Option<Vec<ProxyCommand>> {
    let mut commands = Vec::new();
    for name in ["webproxy", "securewebproxy", "socksfirewallproxy"] {
        let text = query(&format!("-get{name}"))?;
        let state = switch(field(&text, "Enabled")?)?;
        let host = field(&text, "Server").unwrap_or_default();
        let port = field(&text, "Port").unwrap_or_default();
        if field(&text, "Authenticated Proxy Enabled").is_some_and(|v| switch(v) != Some("off")) {
            return None;
        }
        if !host.is_empty() && port.parse::<u16>().is_ok_and(|p| p > 0) {
            commands.push(networksetup(&[&format!("-set{name}"), service, host, port]));
        } else if state == "on" {
            return None;
        }
        commands.push(networksetup(&[&format!("-set{name}state"), service, state]));
    }
    let bypass = query("-getproxybypassdomains")?;
    let mut args = vec!["-setproxybypassdomains", service];
    if bypass.trim().is_empty() || bypass.starts_with("There aren't any") {
        args.push("Empty");
    } else {
        args.extend(bypass.lines().filter(|line| !line.is_empty()));
    }
    commands.push(networksetup(&args));
    let pac = query("-getautoproxyurl")?;
    let state = switch(field(&pac, "Enabled")?)?;
    let url = field(&pac, "URL").unwrap_or_default();
    if !url.is_empty() && url != "(null)" {
        commands.push(networksetup(&["-setautoproxyurl", service, url]));
    } else if state == "on" {
        return None;
    }
    commands.push(networksetup(&["-setautoproxystate", service, state]));
    let discovery = query("-getproxyautodiscovery")?;
    let state = switch(field(&discovery, "Auto Proxy Discovery")?)?;
    commands.push(networksetup(&["-setproxyautodiscovery", service, state]));
    Some(commands)
}

fn network_services() -> Vec<String> {
    let Ok(output) = Command::new(NETWORKSETUP)
        .arg("-listallnetworkservices")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
    else {
        return Vec::new();
    };
    if !output.status.success() {
        return Vec::new();
    }
    parse_network_services(&String::from_utf8_lossy(&output.stdout))
}

fn parse_network_services(stdout: &str) -> Vec<String> {
    stdout
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .filter(|line| !line.starts_with('*'))
        .filter(|line| !line.starts_with("An asterisk "))
        .map(str::to_owned)
        .collect()
}

fn networksetup(args: &[&str]) -> ProxyCommand {
    ProxyCommand::new(NETWORKSETUP, args.iter().copied())
}

fn start_commands(service: &str, target: &Target) -> Vec<ProxyCommand> {
    match target {
        Target::Manual {
            port,
            bypass_domain,
        } => manual_commands(service, *port, bypass_domain),
        Target::Pac { url } => vec![
            networksetup(&["-setwebproxystate", service, "off"]),
            networksetup(&["-setsecurewebproxystate", service, "off"]),
            networksetup(&["-setsocksfirewallproxystate", service, "off"]),
            networksetup(&["-setautoproxyurl", service, url]),
            networksetup(&["-setautoproxystate", service, "on"]),
        ],
    }
}

fn manual_commands(service: &str, port: u16, bypass_domain: &[String]) -> Vec<ProxyCommand> {
    let port = port.to_string();
    vec![
        networksetup(&["-setproxyautodiscovery", service, "off"]),
        networksetup(&["-setautoproxystate", service, "off"]),
        networksetup(&["-setwebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsecurewebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsocksfirewallproxy", service, PROXY_HOST, &port]),
        bypass_command(service, bypass_domain),
        networksetup(&["-setwebproxystate", service, "on"]),
        networksetup(&["-setsecurewebproxystate", service, "on"]),
        networksetup(&["-setsocksfirewallproxystate", service, "on"]),
    ]
}

fn bypass_command(service: &str, bypass_domain: &[String]) -> ProxyCommand {
    let mut args = vec!["-setproxybypassdomains", service];
    let domains = without_wininet_local(bypass_domain);
    if domains.is_empty() {
        args.push("Empty");
    } else {
        args.extend(domains);
    }
    networksetup(&args)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn saves_old_ports_pac_bypass_and_discovery_before_overriding() {
        let commands = restore_commands("Wi-Fi", |option| {
            Some(match option {
            "-getproxyautodiscovery" => "Auto Proxy Discovery: On",
            "-getautoproxyurl" => "URL: http://127.0.0.1:7070/a.pac\nEnabled: Yes",
            "-getproxybypassdomains" => "localhost\n*.example.test",
            _ => "Enabled: Yes\nServer: 127.0.0.1\nPort: 8888\nAuthenticated Proxy Enabled: 0",
        }.into())
        })
        .unwrap();
        let args: Vec<_> = commands.into_iter().map(|c| c.args).collect();
        assert_eq!(args[0], ["-setwebproxy", "Wi-Fi", "127.0.0.1", "8888"]);
        assert_eq!(
            args[6],
            [
                "-setproxybypassdomains",
                "Wi-Fi",
                "localhost",
                "*.example.test"
            ]
        );
        assert_eq!(args[7][2], "http://127.0.0.1:7070/a.pac");
        assert_eq!(args[9], ["-setproxyautodiscovery", "Wi-Fi", "on"]);
    }

    #[test]
    fn refuses_to_overwrite_unreadable_or_authenticated_settings() {
        assert!(restore_commands("Wi-Fi", |_| None).is_none());
        assert!(restore_commands("Wi-Fi", |_| Some(
            "Enabled: Yes\nServer: proxy.example.test\nPort: 8080\nAuthenticated Proxy Enabled: 1"
                .into()
        ))
        .is_none());
    }

    #[test]
    fn filters_the_service_list_header_disabled_services_and_blanks() {
        let services = parse_network_services(
            "An asterisk (*) denotes that a network service is disabled.\n\
             Wi-Fi\n\
             *Thunderbolt Bridge\n\
             USB 10/100/1000 LAN\n\n",
        );
        assert_eq!(services, ["Wi-Fi", "USB 10/100/1000 LAN"]);
    }

    #[test]
    fn passes_bypass_domains_as_separate_arguments() {
        let command = bypass_command("Wi-Fi", &["localhost".into(), "*.lan".into()]);
        assert_eq!(
            command.args,
            ["-setproxybypassdomains", "Wi-Fi", "localhost", "*.lan"]
        );
    }

    #[test]
    fn leaves_out_the_wininet_local_entry() {
        let command = bypass_command("Wi-Fi", &["<local>".into(), "*.lan".into()]);
        assert_eq!(command.args, ["-setproxybypassdomains", "Wi-Fi", "*.lan"]);
        assert_eq!(
            bypass_command("Wi-Fi", &["<local>".into()]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn uses_empty_when_clearing_bypass_domains() {
        assert_eq!(
            bypass_command("Wi-Fi", &[]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn configures_values_before_enabling_proxy_states() {
        let flags: Vec<_> = manual_commands("Wi-Fi", 7890, &[])
            .into_iter()
            .map(|command| command.args[0].clone())
            .collect();
        assert_eq!(
            flags,
            [
                "-setproxyautodiscovery",
                "-setautoproxystate",
                "-setwebproxy",
                "-setsecurewebproxy",
                "-setsocksfirewallproxy",
                "-setproxybypassdomains",
                "-setwebproxystate",
                "-setsecurewebproxystate",
                "-setsocksfirewallproxystate",
            ]
        );
    }

    #[test]
    fn turns_the_manual_proxies_off_before_pointing_at_the_pac_url() {
        let target = Target::Pac {
            url: "http://127.0.0.1:5/flclash.pac?v=0".into(),
        };
        let args: Vec<Vec<String>> = start_commands("Wi-Fi", &target)
            .into_iter()
            .map(|command| command.args)
            .collect();
        assert_eq!(
            args,
            [
                vec!["-setwebproxystate", "Wi-Fi", "off"],
                vec!["-setsecurewebproxystate", "Wi-Fi", "off"],
                vec!["-setsocksfirewallproxystate", "Wi-Fi", "off"],
                vec![
                    "-setautoproxyurl",
                    "Wi-Fi",
                    "http://127.0.0.1:5/flclash.pac?v=0"
                ],
                vec!["-setautoproxystate", "Wi-Fi", "on"],
            ]
        );
    }
}
