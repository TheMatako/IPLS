---
title: Volatility 3
package: volatility3
summary: Memory forensics framework
tags:
  - blue-team
---

# Volatility 3 — Practical Guide

## 1. Executive Summary & Core Concept

**Volatility 3** (binary entry point: `vol` or `volatility3`) is the official rewrite of the industry-standard memory forensics framework. It is used to analyze volatility-based RAM dumps captured from Linux, Windows, and macOS systems to investigate incidents, detect malware, extract credentials, and reconstruct volatile system state.

- **Primary Goal:** Volatile memory (RAM) extraction analysis, digital forensics, incident response, and malware artifact detection.
- **Architectural Shift:** Unlike Volatility 2, Volatility 3 completely automates profile selection using an online/offline Symbol Table Provider system (ISF - Intermediate Symbol Format) rather than requiring manual OS profiles.
- **Plugin Architecture:** Organizes capabilities by target operating system (`windows.*`, `linux.*`, `mac.*`).

---

## 2. Essential Parameters & Options

| Parameter / Flag | Category | Description |
| :--- | :--- | :--- |
| `-f <file>` | Target | Specifies the path to the raw memory image (`.raw`, `.dmp`, `.vmem`, `.mem`). |
| `-o <dir>` | Output | Sets the directory where extracted artifacts, dumps, and reports will be saved. |
| `-v`, `-vv`, `-vvv` | Verbosity | Increases log verbosity level (useful for debugging missing symbol tables). |
| `-s <path>` | Symbols | Adds a custom local path for offline symbol files (`.json.xz`). |
| `windows.<plugin>` | Execution | Runs a specific Windows analysis plugin (e.g., `windows.pslist`, `windows.pstree`). |
| `linux.<plugin>` | Execution | Runs a specific Linux analysis plugin (e.g., `linux.bash`, `linux.pslist`). |
| `mac.<plugin>` | Execution | Runs a specific macOS analysis plugin (e.g., `mac.list_files`). |
| `--pid <PID>` | Plugin Option | Filters extraction or analysis for a specific Process ID (used with dump plugins). |
| `--dump` | Action | Instructs supported plugins to dump identified memory regions or files to disk. |

---

## 3. Practical Examples

### Example 1: Reconstructing Process Execution & Parent-Child Hierarchy

#### Command Input

```bash
vol -f memory_dump.raw windows.pstree.PsTree
```

#### Input Breakdown

- `-f memory_dump.raw`: Path to the target raw Windows memory capture.
- `windows.pstree.PsTree`: Executes the process tree plugin to inspect active, terminated, and hidden processes along with parent PID relationships.

#### Sample Output

```text
Volatility 3 Framework 2.5.0
Progress:  100.00  PDB scanning finished                        
PID PPID ImageFileName Offset Threads Handles SessionId Wow64 Create Time
*** 4 0 System 0xfa8002068040 142 - - False 2026-10-10 08:12:01.000000 
. 344 4 smss.exe 0xfa80028d0060 2 - - False 2026-10-10 08:12:01.000000 
.. 412 344 csrss.exe 0xfa8002958060 11 - - 0 False 2026-10-10 08:12:02.000000 
.. 460 344 wininit.exe 0xfa800298a060 3 - - 0 False 2026-10-10 08:12:02.000000 
... 524 460 services.exe 0xfa80029a1060 8 - - 0 False 2026-10-10 08:12:02.000000 
.... 1840 524 svchost.exe 0xfa8003112060 14 - - 0 False 2026-10-10 08:12:10.000000 
..... 4812 1840 powershell.exe 0xfa8003a21060 8 - 0 False 2026-10-10 09:45:12.000000 
```

#### Output Analysis

- The indentation indicates process hierarchy.
- **Anomaly Identified:** `powershell.exe` (PID 4812) spawned under `svchost.exe` (PID 1840) at 09:45:12, suggesting potential malicious command execution or post-exploitation activity.

---

### Example 2: Extracting Executable Payloads from Suspicious Processes

#### Command Input

```bash
vol -f memory_dump.raw -o ./extracted_artifacts windows.pslist.PsList --pid 4812 --dump
```

#### Input Breakdown

- `-f memory_dump.raw`: Input memory image.
- `-o ./extracted_artifacts`: Directory where extracted binary files will be dumped.
- `windows.pslist.PsList`: Windows process listing plugin.
- `--pid 4812`: Filters specifically for target process ID 4812 (`powershell.exe`).
- `--dump`: Extracts the binary memory image corresponding to the specified PID.

#### Sample Output

```text
Volatility 3 Framework 2.5.0
Progress:  100.00  PDB scanning finished                        
PID PPID ImageFileName Offset Threads Handles SessionId Wow64 Create Time File output
4812 1840 powershell.exe 0xfa8003a21060 8 - 0 False 2026-10-10 09:45:12.000000 pid.4812.0x400000.dmp
```

#### Output Analysis

- Generates `pid.4812.0x400000.dmp` inside `./extracted_artifacts/`.
- This dumped binary payload can now be submitted to static analysis tools (`yara`, `binwalk`, or `radare2`) for malware reverse engineering.

---

## 4. Best Practices & Cheat Sheet

### Operational & Analysis Considerations

- **Symbol Cache Management:** Ensure system internet access during initial run so Volatility 3 can automatically download public Microsoft/Linux symbol tables, or pre-populate `volatility3/symbols` for air-gapped environments.
- **Malware Memory Injection Detection:** Prefer `windows.malfind.MalFind` over simple process listing to detect unlinked DLLs, injected code sections, and `PAGE_EXECUTE_READWRITE` (RWX) memory allocations.
- **Command Line History:** Use `windows.cmdline.CmdLine` or `linux.bash.Bash` early in investigations to recover executed command history before dumping full memory structures.

### Quick Reference Cheat Sheet

```bash
# List all available plugins (names + descriptions)
vol -h

# Identify a Linux image's kernel banner (OS fingerprinting)
vol -f memory.raw banners.Banners

# Inspect Active Active Network Connections
vol -f memory.raw windows.netscan.NetScan

# Retrieve Command Line Arguments for all Processes
vol -f memory.raw windows.cmdline.CmdLine

# Detect Injected Code Sections & RWX Pages
vol -f memory.raw windows.malfind.MalFind

# Dump LSA secrets / NTLM hashes from memory
vol -f memory.raw windows.hashdump.Hashdump

# Extract In-Memory Registry Hive Files
vol -f memory.raw -o ./hives windows.registry.hivelist.HiveList --dump
```
