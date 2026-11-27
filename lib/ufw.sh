#!/usr/bin/env bash
# Write the incoming allows. Do not enable or disable the firewall.
# ufw enable / ufw disable is the per-machine switch and it persists.
# Home vs cafe cannot be decided from this repo: RFC1918 is every hotel
# NAT, and SSID / gateway MAC / public IP do not belong in a public git.

# 0: iptables answered. 1: nf_tables cannot load on this kernel.
# 2: iptables failed for another reason; its output is on stdout.
#
# After a kernel upgrade the running kernel's module directory is gone.
# iptables-nft then exits "Failed to initialize nft", and ufw aborts the
# whole install with "Couldn't determine iptables version" before it writes
# a rule. That one case is a skip. The allows can be written on a later run.
ufw_iptables_ready() {
    local probe=""
    if probe=$(iptables -V 2>&1); then
        return 0
    fi
    case "$probe" in
        *"Failed to initialize nft"*)
            return 1
            ;;
    esac
    printf '%s\n' "$probe"
    return 2
}

ufw_apply_rules() {
    sudo ufw allow 8010/tcp comment 'VLC Chromecast HTTP stream'
    sudo ufw allow 1900/udp comment 'VLC Chromecast discovery (UPnP)'
    sudo ufw allow 22/tcp comment 'SSH'
    sudo ufw allow 25565/tcp comment 'Minecraft servers'
    sudo ufw allow 4445/udp comment 'Minecraft LAN discovery'
}
