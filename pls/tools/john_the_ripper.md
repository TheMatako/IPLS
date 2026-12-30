---
title: John the Ripper
package: john
summary: CPU password cracking and hash auditing
tags:
  - red-team
---

# John the Ripper - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Password Cracking (CPU)

* **Primary Objective:** Offline password recovery, hash cracking, and password strength auditing.

* **Typical Use Case:** Cracking password hashes extracted from database dumps, operating system files (e.g., Linux `/etc/shadow`, Windows NT hashes), or password-protected archives (ZIP, RAR, PDF).

## 2. Essential Parameters & Flags

Below are the key flags from the official John the Ripper documentation:

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| ----- | ----- | ----- | ----- |
| `--wordlist=[file]` | N/A | Dictionary attack mode using a wordlist file. | e.g., `--wordlist=/usr/share/wordlists/rockyou.txt` |
| `--format=[type]` | N/A | Explicitly specifies the target hash type. | Speeds up execution by skipping auto-detection (e.g., `--format=raw-md5`, `--format=NT`). |
| `--rules` | `--rules=[name]` | Enables wordlist manipulation rules (leetspeak, capitalization, suffix/prefix addition). | Uses default rules if no specific rule set is named (e.g., `--rules=Jumbo`). |
| `--incremental` | `--incremental=[mode]` | Brute-force mode testing all character combinations. | Best used for short passwords or when no wordlist is effective. |
| `--single` | N/A | Single constraint mode; uses information from username and gecos fields as candidate passwords. | Extremely fast; recommended first step when auditing OS account hashes. |
| `--show` | N/A | Displays previously cracked passwords for the specified hash file. | Reads from `john.pot` without re-running the crack job. |
| `--test` | `--test=[time]` | Benchmarks CPU performance across supported hash algorithms. | Used to measure system performance and verify hash format speeds. |
| `--restore` | `--restore=[file]` | Resumes an interrupted cracking session. | Automatically uses default session file if no file name is specified. |

## 3. Practical Examples

### Example 1: Unshadowing Unix Passwords & Wordlist Attack with Rules

#### Scenario

Combine Linux `/etc/passwd` and `/etc/shadow` files into a crackable format using `unshadow`, then perform a dictionary attack using a wordlist and mutation rules.

#### Command Input

```bash
unshadow /etc/passwd /etc/shadow > hashes.txt
john --wordlist=/usr/share/wordlists/rockyou.txt --rules --format=sha512crypt hashes.txt

```

#### Command Breakdown

* `unshadow`: Built-in John utility that merges user account details and encrypted shadow hashes into a single compatible input file.

* `john`: Base executable.

* `--wordlist=/usr/share/wordlists/rockyou.txt`: Specifies the candidate password dictionary.

* `--rules`: Applies mutation rules (e.g., adding numbers, toggling case) to every word in the dictionary.

* `--format=sha512crypt`: Specifies the Linux SHA-512 crypt hashing algorithm ($6$).

* `hashes.txt`: Input target file containing the unshadowed account data.

#### Sample Output

```text
Loaded 2 password hashes with 2 different salts (sha512crypt, SHA-512 [32/64])
Cost 1 (iteration count) is 5000 for all loaded hashes
Will run 4 OpenMP threads
Press 'q' or Ctrl-C to abort, 'h' for help, Ctrl-S for status
password123      (user1)
Secret1!         (admin)
2g 0:00:00:04 100% 0.4914g/s 1250p/s 2500c/s 2500C/s password123..Secret1!
Use the "--show" option to display all of the cracked passwords reliably
Session completed

```

#### Output Analysis

* **Loaded Hashes:** Identified 2 distinct SHA-512 hashes.

* **Cracked Credentials:** Successfully cracked `user1` (`password123`) and `admin` (`Secret1!`).

* **Performance:** Completed in 4 seconds averaging 1,250 guesses per second across 4 CPU threads.

### Example 2: Auditing Hash Lists & Reviewing Stored Results

#### Scenario

Identify raw MD5 hashes stored in a text file and retrieve previously cracked passwords stored in the John potfile (`john.pot`).

#### Command Input

```bash
john --format=raw-md5 hashes_md5.txt
john --show --format=raw-md5 hashes_md5.txt

```

#### Command Breakdown

* `--format=raw-md5`: Forces processing as unsalted raw MD5 hashes.

* `hashes_md5.txt`: Target file containing raw hex MD5 strings.

* `--show`: Queries internal session storage (`john.pot`) and prints recovered plaintext credentials for matched hashes.

#### Sample Output

```text
Loaded 3 password hashes with no salts (raw-md5 [Raw MD5 128/64])
Press 'q' or Ctrl-C to abort, 'h' for help, Ctrl-S for status
admin123         (?)
0g 0:00:00:01 100% 0/s 2000000p/s 2000000c/s admin123
Session completed

--- Output for --show ---
?:admin123
?:password
?:123456

3 password hashes cracked, 0 left

```

#### Output Analysis

* **Instant Recovery:** 3 out of 3 hashes were matched and revealed from memory/potfile without requiring a long computational run.

* **Formatting:** Displays results in `username/hash_id:plaintext` format.

## 4. Key Considerations & Best Practices

* **Format Explicitly:** Auto-detection can be slow or ambiguous when dealing with ambiguous hash structures (e.g., raw MD5 vs NTLM). Always specify `--format=` when the target hash type is known.

* **Order of Attack Modes:** Follow an optimized cracking methodology:
  1. `--single` mode (fastest, tests account metadata).
  2. `--wordlist=` without rules.
  3. `--wordlist=` with `--rules` (broad expansion).
  4. `--incremental` mode (exhaustive brute-force, slowest).

* **Extracting Hashes from Files:** Use John's included extraction utilities (`zip2john`, `rar2john`, `pdf2john`, `ssh2john`) to convert encrypted files into a format readable by John.

* **Session Management:** Long-running jobs can be safely stopped with `Ctrl+C` and resumed later using `john --restore`.

## 5. Quick Cheat Sheet

```bash
# Crack hashes using default wordlist and rules
john --wordlist=/usr/share/wordlists/rockyou.txt --rules hashes.txt

# Convert archive to John format and crack
zip2john protected.zip > zip.hash
john --format=zip zip.hash

# Display all cracked passwords from potfile
john --show hashes.txt

# Run benchmark test on CPU performance
john --test

# Run brute-force mode on unknown hashes
john --incremental hashes.txt

```
