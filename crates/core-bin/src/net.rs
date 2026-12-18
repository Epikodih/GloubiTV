//! Adresse annoncée aux téléphones (QR de la TV, mDNS).
//!
//! L'interface « par défaut » du système n'est pas toujours la bonne : un
//! partage de connexion USB ou un VPN peut passer devant le Wi-Fi, et le QR
//! mène alors à une adresse que le téléphone ne peut pas joindre (page
//! blanche). On préfère le réseau local : Wi-Fi d'abord, puis Ethernet, en
//! écartant VPN et cartes virtuelles.

use std::net::{IpAddr, Ipv4Addr};

/// Morceaux de nom d'interface à écarter (VPN, machines virtuelles…).
const IGNORED: &[&str] = &[
    "nordlynx",
    "vpn",
    "tun",
    "tap",
    "wireguard",
    "zerotier",
    "tailscale",
    "hamachi",
    "vethernet",
    "virtualbox",
    "vmware",
    "hyper-v",
    "docker",
    "wsl",
    "loopback",
    "bluetooth",
    "rndis",
];

/// Meilleure adresse IPv4 du réseau local parmi `(nom, adresse)`.
pub fn pick(interfaces: &[(String, IpAddr)]) -> Option<Ipv4Addr> {
    interfaces
        .iter()
        .filter_map(|(name, ip)| match ip {
            IpAddr::V4(v4) => Some((name.to_lowercase(), *v4)),
            IpAddr::V6(_) => None,
        })
        .filter(|(name, ip)| {
            !ip.is_loopback()
                && !ip.is_link_local()
                && !ip.is_unspecified()
                && !IGNORED.iter().any(|w| name.contains(w))
        })
        .max_by_key(|(name, ip)| score(name, *ip))
        .map(|(_, ip)| ip)
}

fn score(name: &str, ip: Ipv4Addr) -> u8 {
    let o = ip.octets();
    // Box et Wi-Fi domestiques : 192.168.x.x ; les partages de connexion
    // et réseaux d'opérateur sont plus souvent en 10.x ou 172.x.
    let range = match o {
        [192, 168, ..] => 3,
        [172, 16..=31, ..] => 2,
        [10, ..] => 1,
        _ => 0,
    };
    let kind = if ["wi-fi", "wifi", "wlan", "wireless", "wl"]
        .iter()
        .any(|w| name.contains(w))
    {
        4
    } else if name.contains("ethernet") || name.starts_with("eth") || name.starts_with("en") {
        2
    } else {
        0
    };
    range + kind
}

/// Adresse à annoncer : le réseau local choisi par [`pick`], sinon celle
/// de l'interface par défaut.
pub fn lan_host() -> Option<String> {
    local_ip_address::list_afinet_netifas()
        .ok()
        .and_then(|list| pick(&list))
        .map(|ip| ip.to_string())
        .or_else(|| local_ip_address::local_ip().ok().map(|ip| ip.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn list(items: &[(&str, &str)]) -> Vec<(String, IpAddr)> {
        items
            .iter()
            .map(|(n, ip)| (n.to_string(), ip.parse().unwrap()))
            .collect()
    }

    #[test]
    fn wifi_plutot_que_partage_usb_et_vpn() {
        // Le PC de dev : partage USB d'un téléphone (par défaut), NordVPN,
        // cartes sans adresse, puis le Wi-Fi de la box.
        let l = list(&[
            ("NordLynx", "10.5.0.2"),
            ("Ethernet 3", "10.65.217.215"),
            (
                "OpenVPN Data Channel Offload for NordVPN",
                "169.254.156.195",
            ),
            ("Local Area Connection* 9", "169.254.234.32"),
            ("Wi-Fi", "192.168.1.31"),
            ("Loopback Pseudo-Interface 1", "127.0.0.1"),
            ("Wi-Fi", "fe80::1"),
        ]);
        assert_eq!(pick(&l), Some(Ipv4Addr::new(192, 168, 1, 31)));
    }

    #[test]
    fn ethernet_seul_et_partage_iphone() {
        let l = list(&[
            ("Ethernet", "192.168.0.10"),
            ("vEthernet (WSL)", "172.28.0.1"),
        ]);
        assert_eq!(pick(&l), Some(Ipv4Addr::new(192, 168, 0, 10)));
        // PC branché au partage de connexion d'un iPhone, en Wi-Fi.
        let l = list(&[("Wi-Fi", "172.20.10.3"), ("NordLynx", "10.5.0.2")]);
        assert_eq!(pick(&l), Some(Ipv4Addr::new(172, 20, 10, 3)));
        // Linux.
        let l = list(&[
            ("lo", "127.0.0.1"),
            ("docker0", "172.17.0.1"),
            ("wlp2s0", "192.168.1.7"),
        ]);
        assert_eq!(pick(&l), Some(Ipv4Addr::new(192, 168, 1, 7)));
    }

    #[test]
    fn rien_d_utilisable() {
        let l = list(&[("Loopback", "127.0.0.1"), ("NordLynx", "10.5.0.2")]);
        assert_eq!(pick(&l), None);
    }
}
