---
title: TShark
package: wireshark-cli
summary: Terminal network protocol analyzer
tags:
  - blue-team
  - network
---

# TShark — Practical Guide

## 1. Executive Summary & Core Concept

**TShark** is a terminal-oriented network packet analyzer and the command-line equivalent of Wireshark. Built upon the `libpcap`/`Npcap` libraries, it reads live traffic from network interfaces or parses pre-recorded packet capture (`.pcap`/`.pcapng`) files to perform deep packet inspection, display filters, and statistics extraction.

* **Primary Goal:** Network traffic capture, protocol analysis, automated PCAP parsing, and forensic packet filtering.
* **Filter Engines:** Supports two distinct filtering languages:
  1. **Capture Filters:** Lower-level Berkeley Packet Filter (BPF) syntax used while capturing live traffic.
  2. **Display Filters:** Advanced Wireshark display filter syntax (`-Y`) used for deep field-level inspection.
* **Output Capabilities:** Outputs formatted text to stdout, extracts specific packet fields (`-T fields`), or writes raw traffic directly to `.pcap` files.

---

## 2. Essential Parameters & Options

| Parameter / Flag | Category | Description |
| :--- | :--- | :--- |
| `-i <interface>` | Interface | Specifies the network interface or pipe to capture from (e.g., `1`, `eth0`, `any`). |
| `-D` | Interface | Lists all available network interfaces on the host system and exits. |
| `-r <file>` | Input | Reads packet data from an input file (`.pcap`, `.pcapng`). |
| `-w <file>` | Output | Writes raw packet data to a file instead of parsing and displaying to stdout. |
| `-f <BPF filter>` | Live Filter | Sets the capture filter (BPF syntax) applied during live packet capture. |
| `-Y <display filter>` | Read Filter | Applies a Wireshark display filter to process matching packets. |
| `-T <format>` | Output Format | Sets the text output format (`text`, `fields`, `json`, `ek`, `psml`, `pdml`). |
| `-e <field>` | Field Extraction | Specifies the exact packet field to print (requires `-T fields`, e.g., `-e ip.src -e ip.dst`). |
| `-E <option>` | Formatting | Defines field output controls (e.g., `header=y`, `separator=/t`, `quote=d`). |
| `-z <statistics>` | Statistics | Calculates protocol and network statistics (e.g., `-z conv,ip`, `-z io,phs`). |
| `-c <count>` | Capture Control | Sets a maximum packet capture limit, exiting automatically once reached. |
| `-n` | Resolution | Disables network name resolution (prevents DNS lookups for IP addresses). |

---

## 3. Practical Examples

### Example 1: Extracting Specific Fields to CSV/TSV Format

#### Scenario

Parse an offline packet capture (`suspicious_traffic.pcap`) to extract source IP, destination IP, HTTP host, and requested URI for all HTTP GET/POST requests without displaying full packet headers.

#### Command Input

```bash
tshark -r suspicious_traffic.pcap -Y "http.request.method in {\"GET\", \"POST\"}" -T fields -e frame.number -e ip.src -e ip.dst -e http.request.method -e http.host -e http.request.uri -E header=y -E separator=/t
```

#### Input Breakdown

* `-r suspicious_traffic.pcap`: Reads the target PCAP file.
* `-Y "http.request.method in {\"GET\", \"POST\"}"`: Display filter isolating HTTP GET and POST requests.
* `-T fields`: Switches output mode from standard packet summary to individual field extraction.
* `-e frame.number -e ip.src -e ip.dst ...`: Specifies the exact fields to extract.
* `-E header=y -E separator=/t`: Prints column headers and uses tabs as field delimiters.

#### Sample Output

```text
frame.number ip.src ip.dst http.request.method http.host http.request.uri
14 192.168.1.50 93.184.216.34 GET example.com /index.html
28 192.168.1.50 104.18.23.45 POST api.target.local /v1/login
```

#### Output Analysis

* Clean, structured tab-separated output isolating requested web targets and source IP addresses.
* Ideal for pipe-based post-processing with Unix tools like `awk`, `cut`, `grep`, or redirection to `.csv`.

---

### Example 2: Generating Protocol Hierarchy & Conversation Statistics

#### Scenario

Analyze a network capture to summarize protocol distribution across the capture and identify the top IP-to-IP conversations by bandwidth usage.

#### Command Input

```bash
tshark -r network_dump.pcap -q -z io,phs -z conv,ip
```

#### Input Breakdown

* `-r network_dump.pcap`: Reads input capture file.
* `-q`: Suppresses standard packet-by-packet output to display only the requested statistical reports.
* `-z io,phs`: Generates Protocol Hierarchy Statistics (PHS).
* `-z conv,ip`: Calculates IP-layer endpoint conversation statistics.

#### Sample Output

```text
===================================================================
Protocol Hierarchy Statistics
Filter: 

eth                                      frames:1200 bytes:840200
  ip                                     frames:1180 bytes:832000
    tcp                                  frames:950  bytes:720000
      http                               frames:400  bytes:350000
      tls                                frames:500  bytes:350000
    udp                                  frames:230  bytes:112000
      dns                                frames:230  bytes:112000
===================================================================
IPv4 Conversations
Filter:<No Filter>
                                 |       <-      |       ->      |     Total     |
                                 | Frames  Bytes | Frames  Bytes | Frames  Bytes |
192.168.1.50     104.18.23.45        350   280000    250   150000    600   430000
192.168.1.50     93.184.216.34       200   180000    150   110000    350   290000
```

#### Output Analysis

* **Protocol Hierarchy:** Quantifies layer-by-layer frame and byte counts, highlighting high HTTP/TLS traffic.
* **Conversations Summary:** Immediately identifies `192.168.1.50` <-> `104.18.23.45` as the highest bandwidth-consuming pair (600 frames, 430 KB).

---

## 4. Best Practices & Cheat Sheet

### Operational Considerations

* **Display Filters vs Capture Filters:** Always use `-f` (BPF syntax) when capturing live traffic to minimize CPU utilization and kernel packet drops. Use `-Y` for complex field-level analysis during PCAP processing.
* **DNS Resolution Overhead:** Always append `-n` during real-time processing or large file parsing to prevent latency introduced by reverse DNS resolution.
* **Memory Optimization:** For extremely large capture files, extract only required fields using `-T fields -e <field>` rather than outputting full XML/JSON representations (`-T pdml` / `-T json`).

### Quick Reference Cheat Sheet

```bash
# List all available network interfaces
tshark -D

# Capture live traffic on interface eth0 and write to PCAP
tshark -i eth0 -n -f "tcp port 80" -w http_capture.pcap

# Read PCAP file and display HTTP GET requests
tshark -r capture.pcap -Y "http.request.method == \"GET\""

# Extract unique DNS queries from a PCAP file
tshark -r capture.pcap -Y "dns.flags.response == 0" -T fields -e dns.qry.name | sort -u

# Extract exported objects (HTTP files) from capture
tshark -r capture.pcap --export-objects "http,./extracted_files" -q
```
