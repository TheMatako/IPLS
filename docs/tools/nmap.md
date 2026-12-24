---
title: Nmap
package: nmap
summary: Discover hosts, open ports, and services on a network
tags:
  - red-team
  - blue-team
  - network
---

# Nmap - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Recon / Network Scanning
* **Primary Objective:** Network discovery, host detection, port scanning, OS fingerprinting, and service/version detection.
* **Typical Use Case:** Identifying active hosts on a network, discovering open ports, and auditing running network services for penetration testing or security compliance.

## 2. Essential Parameters & Flags

Below are the key flags from the official Nmap reference specification:

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| ----- | ----- | ----- | ----- |
| `-sS` | N/A | TCP SYN scan (Half-open scanning). | Default scan type for privileged users. Fast and stealthy (does not complete TCP 3-way handshake). |
| `-sT` | N/A | TCP Connect scan. | Default scan type for non-root users. Completes the full TCP 3-way handshake. |
| `-sU` | N/A | UDP scan. | Used for scanning UDP services (DNS, SNMP, DHCP). Slower than TCP scanning. |
| `-sV` | N/A | Service/version detection. | Probes open ports to determine service name, software version, and banner info. |
| `-O` | N/A | OS detection. | Enables remote OS detection using TCP/IP stack fingerprinting. Requires root. |
| `-sC` | `--script=default` | Script scan using default NSE scripts. | Executes the default Nmap Scripting Engine scripts, mostly for service enumeration. Use `--script vuln` for vulnerability checks. |
| `-p [ports]` | N/A | Port specification. | Define specific ports (e.g., `-p 80,443`), ranges (`-p 1-1024`), or all ports (`-p-`). |
| `-T[0-5]` | N/A | Timing template. | Sets speed and aggression: `T0` (Paranoid), `T3` (Normal), `T4` (Aggressive - Recommended), `T5` (Insane). |
| `-Pn` | N/A | Disable host discovery. | Treats all target IPs as online and skips host discovery entirely, not only ICMP. Useful when a firewall blocks discovery probes, but slower on large ranges. |
| `-oA [file]` | N/A | Output all formats. | Generates output simultaneously in standard (`.nmap`), XML (`.xml`), and Grepable (`.gnmap`) formats. |

## 3. Practical Examples

### Example 1: Full Service & OS Enumeration Scan

#### Scenario

Perform a standard enumeration scan against a target server to determine running services, software versions, and operating system details.

#### Command Input

```bash
sudo nmap -sS -sV -sC -O -p 1-1024 -T4 -oA target_enum 192.0.2.50
```

#### Command Breakdown

* `sudo`: Executes as root (required for SYN scan `-sS` and OS detection `-O`).
* `nmap`: Base executable.
* `-sS`: Uses fast TCP SYN scan.
* `-sV`: Identifies exact software versions running on open ports.
* `-sC`: Runs the default NSE enumeration scripts.
* `-O`: Fingerprints the operating system.
* `-p 1-1024`: Restricts scan to well-known ports (1 through 1024).
* `-T4`: Uses aggressive timing for faster execution on modern networks.
* `-oA target_enum`: Saves output files as `target_enum.nmap`, `target_enum.xml`, and `target_enum.gnmap`.
* `192.0.2.50`: Target IP address.

#### Sample Output

Illustrative output: values depend on the target.

```text
Starting Nmap 7.94 ( https://nmap.org ) at 2026-10-08 12:00 UTC
Nmap scan report for 192.0.2.50
Host is up (0.0015s latency).
Not shown: 1021 closed tcp ports (reset)
PORT    STATE SERVICE  VERSION
22/tcp  open  ssh      OpenSSH 8.9p1 Ubuntu 3ubuntu0.1 (Ubuntu Linux; protocol 2.0)
| ssh-hostkey: 
|_  256 3a:4b:5c:6d... (ED25519)
80/tcp  open  http     Apache httpd 2.4.52 ((Ubuntu))
|_http-title: Welcome to Apache2 Ubuntu Default Page
443/tcp open  ssl/http Apache httpd 2.4.52
|_http-server-header: Apache/2.4.52 (Ubuntu)
MAC Address: 00:11:22:33:44:55 (Vendor Name)
Device type: general purpose
Running: Linux 5.X
OS CPE: cpe:/o:linux:linux_kernel:5
OS details: Linux 5.4 - 5.15
Service Info: OS: Linux; CPE: cpe:/o:linux:linux_kernel

Nmap done: 1 IP address (1 host up) scanned in 8.42 seconds
```

#### Output Analysis

* **Open Ports:** Ports `22` (SSH), `80` (HTTP), and `443` (HTTPS) are open.
* **Service Details:** OpenSSH `8.9p1` and Apache httpd `2.4.52` are confirmed running.
* **OS Details:** Linux kernel `5.X`. The service banners indicate Ubuntu.
* **Next Steps:** Check Apache version for known CVEs or perform HTTP directory fuzzing on port 80/443.

---

### Example 2: Subnet Host Discovery & Stealth Web Port Check

#### Scenario

Find the active web services (`80`, `443`, `8080`) on a local `/24` network segment, including on hosts that do not answer discovery probes.

#### Command Input

```bash
sudo nmap -sS -p 80,443,8080 -Pn --open 192.0.2.0/24 -oG web_hosts.gnmap
```

#### Command Breakdown

* `-sS`: Performs stealthy SYN scanning.
* `-p 80,443,8080`: Limits checks specifically to standard web traffic ports.
* `-Pn`: Skips host discovery. On a local Ethernet network, Nmap still uses ARP to find hosts; on a remote network, every address is scanned.
* `--open`: Filters output to display only target hosts that have at least one open port.
* `192.0.2.0/24`: Scans the 256 addresses from `192.0.2.0` to `192.0.2.255`.
* `-oG web_hosts.gnmap`: Writes results in a grepable format for easy parsing with standard CLI tools (`grep`, `awk`).

#### Sample Output

Illustrative output: values depend on the target.

```text
Starting Nmap 7.94 ( https://nmap.org ) at 2026-10-08 12:05 UTC
Nmap scan report for 192.0.2.12
Host is up (0.0020s latency).
PORT   STATE SERVICE
80/tcp open  http

Nmap scan report for 192.0.2.45
Host is up (0.0018s latency).
PORT    STATE SERVICE
80/tcp  open  http
443/tcp open  https

Nmap done: 256 IP addresses (2 hosts up) scanned in 4.12 seconds
```

#### Output Analysis

* **Live Web Servers:** Identified two active hosts (`192.0.2.12` and `192.0.2.45`).
* **Efficiency:** Checking three ports instead of a full range keeps the scan of a local subnet short.

## 4. Key Considerations & Best Practices

* **Privileges:** SYN scans (`-sS`), OS detection (`-O`), and raw packet creation require elevated privileges (`sudo` / root). Without root, Nmap defaults to TCP Connect scan (`-sT`).
* **Performance Tuning:** Use `-T4` for modern networks. For large subnets, speed up scans using `--min-rate [packets/sec]` (e.g., `--min-rate 1000`).
* **Bypassing Firewalls:** If a target host blocks discovery probes, Nmap might report it as down. Use `-Pn` when you know or suspect that the host is up, and avoid it on large ranges: inactive addresses are scanned too.
* **Output Logging:** Always save scan results with `-oA [filename]` to preserve data for reporting and further automated processing.

## 5. Quick Cheat Sheet

```bash
# Fast Ping Sweep (Identify live hosts only)
nmap -sn 192.0.2.0/24

# Quick scan of Top 100 most common ports
nmap -F 192.0.2.10

# Scan ALL 65,535 TCP ports
nmap -p- -T4 192.0.2.10

# Full aggressive scan (OS, versions, default scripts, traceroute)
nmap -A -T4 192.0.2.10

# Scan Top UDP ports
sudo nmap -sU --top-ports 20 192.0.2.10
```

## 6. References

* [Nmap reference guide](https://nmap.org/book/man.html)
* [Host discovery](https://nmap.org/book/man-host-discovery.html)
