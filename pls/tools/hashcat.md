---
title: Hashcat
package: hashcat
summary: GPU-accelerated offline password recovery
tags:
  - red-team
---

# Hashcat - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Password Cracking (GPU Accelerated)

* **Primary Objective:** High-speed offline password recovery and hash auditing leveraging hardware acceleration (GPUs, CPUs, and specialized accelerators).

* **Typical Use Case:** Performing high-throughput dictionary, rule-based, mask (brute-force), and hybrid attacks against raw or salted hashes (e.g., NTLM, MD5, SHA-256, bcrypt, WPA/WPA2 handshakes, and Kerberos tickets).

## 2. Essential Parameters & Flags

Below are the primary flags from the official Hashcat documentation and reference manual:

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| ----- | ----- | ----- | ----- |
| `-m [num]` | `--hash-type` | Specifies the numeric hash type identifier. | Required. Use `hashcat --help` to search mode numbers (e.g., `1000` = NTLM, `0` = MD5). |
| `-a [num]` | `--attack-mode` | Specifies the attack mode algorithm. | `0` = Straight (Wordlist), `1` = Combination, `3` = Mask (Brute-force), `6` = Hybrid Wordlist+Mask. |
| `-o [file]` | `--outfile` | Path to save cracked passwords. | Writes results in `hash:plaintext` format upon successful cracking. |
| `-r [file]` | `--rules-file` | Applies mutation rule files to wordlists. | Can be used multiple times (e.g., `-r rules/best64.rule`). |
| `-w [1-4]` | `--workload-profile` | Controls GPU/CPU execution intensity. | `1` = Low, `2` = Default, `3` = High (Desktop recommended), `4` = Nightmare (Dedicated cracking rig). |
| `-O` | `--optimized-kernel-enable` | Enables optimized OpenCL/CUDA kernels. | Drastically improves speed, but limits maximum password length. |
| `--show` | N/A | Displays previously cracked hashes from the potfile. | Reads directly from `hashcat.potfile` without re-running computations. |
| `--left` | N/A | Displays remaining uncracked hashes from input file. | Useful for filtering out completed hashes during multi-stage campaigns. |
| `-b` | `--benchmark` | Runs hardware benchmark for supported hash types. | Used to measure GPU cracking speed (hashes per second). |
| `--status` | N/A | Automatically updates status screen periodically. | Useful for monitoring temperature, device utilization, and ETA. |

## 3. Practical Examples

### Example 1: NTLM Hash Cracking with Wordlist & Rules

#### Scenario

Perform a GPU-accelerated straight dictionary attack against a list of extracted Windows NTLM hashes using the `best64` rule file for word mutations.

#### Command Input

```bash
hashcat -m 1000 -a 0 -w 3 -O hashes_ntlm.txt /usr/share/wordlists/rockyou.txt -r rules/best64.rule -o cracked.txt
```

#### Command Breakdown

* `hashcat`: Base executable.

* `-m 1000`: Sets the target hash type to `1000` (NTLM / Windows NT).

* `-a 0`: Selects Attack Mode 0 (Straight / Wordlist attack).

* `-w 3`: Uses Workload Profile 3 (High performance, suitable for dedicated desktop use).

* `-O`: Enables optimized code kernels for maximum speed execution.

* `hashes_ntlm.txt`: Input target file containing NTLM hash strings.

* `/usr/share/wordlists/rockyou.txt`: Base candidate password wordlist.

* `-r rules/best64.rule`: Applies 64 standard transformation rules (capitalization, digits, appended symbols) to each wordlist entry.

* `-o cracked.txt`: Saves recovered plaintexts to `cracked.txt`.

#### Sample Output

```text
hashcat (v6.2.6) starting...

OpenCL API (OpenCL 3.0 CUDA 12.0.147) - Platform #1 [NVIDIA Corporation]
========================================================================
* Device #1: NVIDIA GeForce RTX 3080, 10000/10240 MB, 68MCU

Hashes: 3 total, 3 unique
Algorithm: NTLM

Host Memory Access Offset: 0MB
Speed.#1.........:  42105.2 MH/s (8.12ms) @ [32768, 8]

b4b8da4e1f727c69a7c2936230f295b9:Password123!
e19ca24c3b41410d0f54b762356c4122:Admin2024#

Session..........: hashcat
Status...........: Cracked
Hash.Mode........: 1000 (NTLM)
Hash.Target......: hashes_ntlm.txt
Time.Started.....: Fri Oct 09 12:00:00 2026 (1 sec)
Time.Estimated...: Fri Oct 09 12:00:01 2026 (0 secs)
Kernel.Feature...: Pure Kernel
Candidates.Engine: Generated 918000000 candidates
Progress.........: 918000000/918000000 (100.00%)
Rejected.........: 0/918000000 (0.00%)
Restore.Point....: 1434375/1434375 (100.00%)

Started: Fri Oct 09 12:00:00 2026
Stopped: Fri Oct 09 12:00:01 2026
```

#### Output Analysis

* **Performance:** Reached ~42.1 GH/s (GigaHashes per second) using hardware acceleration.

* **Results:** Successfully cracked two hashes (`Password123!` and `Admin2024#`).

* **Output File:** Recovered plaintext entries were logged to `cracked.txt`.

### Example 2: Mask Attack (Custom Brute-Force) for MD5 Hashes

#### Scenario

Crack an MD5 hash where the password structure is known to be 8 characters long: starting with an uppercase letter, followed by 5 lowercase letters, and ending with 2 digits (e.g., `Spring24`).

#### Command Input

```bash
hashcat -m 0 -a 3 hash_md5.txt ?u?l?l?l?l?l?d?d --status
```

#### Command Breakdown

* `-m 0`: Sets the target hash type to `0` (Raw MD5).

* `-a 3`: Selects Attack Mode 3 (Mask / Brute-force attack).

* `hash_md5.txt`: Target file containing the raw MD5 hash.

* `?u?l?l?l?l?l?d?d`: Mask string defining character sets per position:
  * `?u` = Uppercase letter (`A-Z`)
  * `?l` = Lowercase letter (`a-z`)
  * `?d` = Digit (`0-9`)

* `--status`: Displays continuous real-time progress metrics during execution.

#### Sample Output

```text
Session..........: hashcat
Status...........: Cracked
Hash.Mode........: 0 (MD5)
Hash.Target......: 5d41402abc4b2a76b9719d911017c592
Time.Started.....: Fri Oct 09 12:05:00 2026 (2 secs)
Speed.#1.........:   8540.1 MH/s
Candidates.Engine: ?u?l?l?l?l?l?d?d
Progress.........: 1188137600/30891577600 (3.85%)

5d41402abc4b2a76b9719d911017c592:Spring24

Started: Fri Oct 09 12:05:00 2026
Stopped: Fri Oct 09 12:05:02 2026
```

#### Output Analysis

* **Mask Efficiency:** Tested only structural matches matching `?u?l?l?l?l?l?d?d` rather than the full $62^8$ character space, reducing runtime to 2 seconds.

* **Result:** Uncovered target plaintext `Spring24`.

## 4. Key Considerations & Best Practices

* **Finding Hash Modes:** Use `hashcat --help | grep -i [type]` or consult the official Hashcat wiki to identify the exact `-m` mode value.

* **Built-in Mask Symbols:**
  * `?l` = `a-z`
  * `?u` = `A-Z`
  * `?d` = `0-9`
  * `?s` = Special characters (`!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~`)
  * `?a` = All printable ASCII characters (`?l?u?d?s`)

* **Custom Charsets:** Define up to 4 custom character sets using `-1`, `-2`, `-3`, `-4`:
  * `hashcat -m 1000 -a 3 -1 ?l?d hashes.txt ?1?1?1?1?1?1` (scans 6-character strings composed of lowercase letters and digits).

* **Hardware Health & Workload:** Monitor GPU temperatures (`--status`). Use `-w 2` or `-w 3` on personal systems to prevent display lag or hardware overheating.

## 5. Quick Cheat Sheet

```bash
# Search for hash mode ID
hashcat --help | grep -i "kerberos"

# Basic dictionary attack (NTLM)
hashcat -m 1000 -a 0 hashes.txt wordlist.txt

# Rule-based dictionary attack (SHA-256)
hashcat -m 1400 -a 0 hashes.txt wordlist.txt -r rules/best64.rule

# Mask attack (8-digit PIN)
hashcat -m 0 -a 3 hash.txt ?d?d?d?d?d?d?d?d

# Show previously cracked passwords from potfile
hashcat -m 1000 --show hashes.txt

# Run hardware benchmark
hashcat -b
```
