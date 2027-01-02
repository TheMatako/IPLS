---
title: iptables
package: iptables
summary: Configure the Linux kernel IPv4 packet filter and NAT rules
aliases:
  - iptables
tags:
  - blue-team
  - network
---

# iptables - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Host Firewall / Network Filtering
* **Primary Objective:** Define rules in the kernel's Netfilter framework to filter, accept, drop or translate IPv4 packets.
* **Typical Use Case:** Building a host firewall, restricting exposed services, and applying hardening baselines (e.g. ANSSI, CIS).

---

## 2. Essential Parameters & Flags

Rules live in chains (`INPUT`, `OUTPUT`, `FORWARD`) inside tables. The default table is `filter`.

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| :--- | :--- | :--- | :--- |
| `-A` | `--append` | Adds a rule to the end of a chain. | `-I` inserts at the top instead. |
| `-D` | `--delete` | Removes a rule. | Delete by number: `-D INPUT 3`. |
| `-P` | `--policy` | Sets the default policy of a chain. | `-P INPUT DROP` for a deny-by-default host. |
| `-L` | `--list` | Lists the rules of a chain. | Combine with `-n -v --line-numbers`. |
| `-F` | `--flush` | Deletes all rules in a chain. | Clears the ruleset; use with care. |
| `-t` | `--table` | Selects the table (`filter`, `nat`, `mangle`, `raw`, `security`). | Defaults to `filter`. |
| `-p` | `--protocol` | Matches a protocol (`tcp`, `udp`, `icmp`). | Loads the matching module for `--dport`. |
| `-s` / `-d` | `--source` / `--destination` | Matches source / destination address. | Accepts a host or CIDR (`192.0.2.0/24`). |
| `-i` / `-o` | `--in-interface` / `--out-interface` | Matches the input / output interface. | `-i` for `INPUT`, `-o` for `OUTPUT`. |
| `-j` | `--jump` | Target for matching packets. | `ACCEPT`, `DROP`, `RETURN` are built in; `REJECT` is a standard extension. |
| `-m` | `--match` | Loads a match extension (`conntrack`, `tcp`). | e.g. `-m conntrack --ctstate ESTABLISHED`. |
| `--dport` | N/A | Destination port (match extension). | Needs `-p tcp` or `-p udp` to load the match. |
| `-n` | `--numeric` | Shows numeric addresses and ports. | Avoids slow reverse-DNS lookups when listing. |

---

## 3. Practical Examples

### Example 1: Minimal Deny-by-Default Host Firewall

#### Scenario

Allow loopback and already-established connections, permit inbound SSH, then drop everything else on `INPUT`.

#### Command Input

```bash
sudo iptables -A INPUT -i lo -j ACCEPT
sudo iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
sudo iptables -A INPUT -p tcp --dport 22 -j ACCEPT
sudo iptables -P INPUT DROP
```

#### Command Breakdown

* `-A INPUT -i lo -j ACCEPT`: Always allow local loopback traffic.
* `-m conntrack --ctstate ESTABLISHED,RELATED`: Allow replies to connections the host started.
* `-p tcp --dport 22 -j ACCEPT`: Allow new inbound SSH.
* `-P INPUT DROP`: Set the default policy so anything unmatched is dropped.

#### Sample Output

```text
(no output on success; rules are applied silently)
```

#### Output Analysis

* **Order matters:** Rules are evaluated top to bottom; the ACCEPT rules must precede the drop policy.
* **Lockout risk:** Set the SSH rule *before* the `DROP` policy when working remotely.

---

### Example 2: Listing and Deleting a Rule

#### Scenario

Review the current `INPUT` rules with their numbers, then remove one.

#### Command Input

```bash
sudo iptables -L INPUT -n -v --line-numbers
sudo iptables -D INPUT 3
```

#### Command Breakdown

* `-L INPUT`: Lists the rules of the `INPUT` chain.
* `-n`: Shows numeric addresses and ports (no DNS).
* `-v`: Verbose output with interfaces and packet/byte counters.
* `--line-numbers`: Prints a position for each rule.
* `-D INPUT 3`: Deletes rule number 3.

#### Sample Output

```text
Chain INPUT (policy DROP 0 packets, 0 bytes)
num  pkts bytes target  prot opt in  out source       destination
1      12   960 ACCEPT  all  --  lo  *   0.0.0.0/0    0.0.0.0/0
2     140  9k   ACCEPT  all  --  *   *   0.0.0.0/0    0.0.0.0/0  ctstate ESTABLISHED,RELATED
3       3   180 ACCEPT  tcp  --  *   *   0.0.0.0/0    0.0.0.0/0  tcp dpt:22
```

Illustrative output: counters depend on traffic.

#### Output Analysis

* **Numbered rules:** `--line-numbers` lets you target a rule precisely for `-D`.
* **Persistence:** Rules are lost on reboot unless saved (e.g. `iptables-save` / a systemd service).

---

## 4. Key Considerations & Best Practices

* **Persistence:** Runtime rules do not survive a reboot. Save them with `iptables-save` and restore them at boot.
* **IPv6:** `iptables` only handles IPv4; use `ip6tables` for IPv6, or both are left open.
* **nftables backend:** On modern systems `iptables` is often the `iptables-nft` compatibility layer over nftables; `nft` is the long-term successor.
* **Standards:** When applying a rule as a hardening measure, cite the baseline it comes from (ANSSI BP-028, CIS) in the related documentation.

---

## 5. Quick Cheat Sheet

```bash
# List all rules with numbers (no DNS), verbose
sudo iptables -L -n -v --line-numbers

# Allow inbound HTTPS
sudo iptables -A INPUT -p tcp --dport 443 -j ACCEPT

# Block an address
sudo iptables -A INPUT -s 192.0.2.66 -j DROP

# Flush every rule in the filter table
sudo iptables -F

# Save and restore the ruleset
sudo iptables-save > rules.v4
sudo iptables-restore < rules.v4
```

---

## 6. References

* [iptables(8) manual](https://ipset.netfilter.org/iptables.man.html)
* [iptables-extensions(8) (`--dport`, `REJECT`, matches)](https://ipset.netfilter.org/iptables-extensions.man.html)
