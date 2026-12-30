---
title: netstat
package: net-tools
summary: Display network connections, listening sockets, routing tables and interface stats
aliases:
  - netstat
tags:
  - blue-team
  - network
---

# netstat - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Host Network Inspection
* **Primary Objective:** Display active connections, listening sockets, routing tables, interface statistics and protocol counters.
* **Typical Use Case:** Checking which services are exposed on a host and which process owns each socket during triage or hardening.

> **Note:** The official man page marks `netstat` as mostly obsolete. The modern replacement is `ss` (see Best Practices).

---

## 2. Essential Parameters & Flags

Options are usually combined, for example `netstat -tulpn`.

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| :--- | :--- | :--- | :--- |
| `-t` | `--tcp` | Shows TCP sockets. | Combine with `-u` for TCP and UDP. |
| `-u` | `--udp` | Shows UDP sockets. | |
| `-l` | `--listening` | Shows only listening sockets. | Omitted by default. |
| `-a` | `--all` | Shows both listening and non-listening sockets. | |
| `-n` | `--numeric` | Shows numeric addresses, ports and users. | Avoids slow DNS resolution. |
| `-p` | `--program` | Shows the PID and name owning each socket. | Requires root to see others' sockets. |
| `-r` | `--route` | Displays the kernel routing table. | Replaced by `ip route`. |
| `-i` | `--interfaces` | Shows interface stats and error counters. | Replaced by `ip -s link`. |
| `-s` | `--statistics` | Shows per-protocol (SNMP) summary statistics. | Useful for spotting drops/retransmits. |
| `-e` | `--extend` | Shows extra detail (repeat for more). | |
| `-c` | `--continuous` | Refreshes the output every second. | |

---

## 3. Practical Examples

### Example 1: Listing Exposed Services with Their Processes

#### Scenario

Find every listening TCP and UDP port on the host and the process behind each.

#### Command Input

```bash
sudo netstat -tulpn
```

#### Command Breakdown

* `-t`: TCP sockets.
* `-u`: UDP sockets.
* `-l`: Listening sockets only.
* `-p`: Owning PID and program name.
* `-n`: Numeric addresses and ports.

#### Sample Output

```text
Proto Recv-Q Send-Q Local Address      Foreign Address  State    PID/Program name
tcp        0      0 0.0.0.0:22         0.0.0.0:*        LISTEN   712/sshd
tcp        0      0 127.0.0.1:5432     0.0.0.0:*        LISTEN   990/postgres
udp        0      0 0.0.0.0:68         0.0.0.0:*                 640/dhclient
```

Illustrative output: values depend on the host.

#### Output Analysis

* **Exposure:** `sshd` listens on all interfaces (`0.0.0.0:22`); `postgres` is bound to localhost only.
* **Attribution:** `-p` ties each open port to a process, which is the key triage step.

---

### Example 2: Viewing the Routing Table

#### Scenario

Show the kernel routing table with numeric addresses.

#### Command Input

```bash
netstat -rn
```

#### Command Breakdown

* `-r`: Kernel routing table.
* `-n`: Numeric addresses (no DNS).

#### Sample Output

```text
Kernel IP routing table
Destination     Gateway      Genmask         Flags  Iface
0.0.0.0         192.0.2.1    0.0.0.0         UG     eth0
192.0.2.0       0.0.0.0      255.255.255.0   U      eth0
```

Illustrative output: routes depend on the host.

#### Output Analysis

* **Default route:** `0.0.0.0` via `192.0.2.1` is the gateway (`UG` flag).
* **Modern equivalent:** `ip route` returns the same information.

---

## 4. Key Considerations & Best Practices

* **Prefer `ss`:** The man page recommends the netlink-based `ss`, which is faster on busy hosts. Rough equivalents:
  * `netstat -tulpn` -> `ss -tulpn`
  * `netstat -r` -> `ip route`
  * `netstat -i` -> `ip -s link`
* **Privileges:** Without root, `-p` shows a hyphen for sockets you do not own.
* **Availability:** `netstat` ships in the `net-tools` package, which is not installed by default on many minimal systems.

---

## 5. Quick Cheat Sheet

```bash
# All listening TCP/UDP ports with owning process
sudo netstat -tulpn

# All TCP connections, numeric
netstat -tan

# Routing table (prefer: ip route)
netstat -rn

# Per-protocol statistics
netstat -s
```

---

## 6. References

* [netstat(8) manual](https://man7.org/linux/man-pages/man8/netstat.8.html)
* [ss(8) manual (modern replacement)](https://man7.org/linux/man-pages/man8/ss.8.html)
