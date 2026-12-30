---
title: Impacket (overview)
package: impacket
summary: Python toolkit for network protocols
tags:
  - red-team
  - network
---

# Impacket - Global Master Guide & Architecture

## 1. Overview & Architecture

* **Category:** Active Directory / IAM / Network Protocols

* **Primary Objective:** A Python library and suite of executable standalone scripts for low-level manipulation of network protocols (SMB, MSRPC, Kerberos, LDAP, NTLM, TDS).

* **Architecture:**
  * **Core Library (`impacket/`):** Provides protocol parsers, encryption routines, and packet construction classes.
  * **Example Scripts (`examples/`):** Standalone CLI utilities built on top of the library, designed for penetration testing, Active Directory auditing, and post-exploitation.

---

## 2. Global Authentication & Target Syntax

Impacket scripts follow a standardized command-line syntax across almost all utilities. Understanding these common parameters eliminates redundant learning across individual scripts.

### Target Connection Format

```text
[domain/][username][:password]@[target_ip_or_hostname]

```

### Universal Flags & Authentication Options

| Flag | Description | Recommended Usage / Notes |
| ----- | ----- | ----- |
| `-dc-ip [IP]` | IP address of the Domain Controller. | Essential when DNS resolution fails or targeting specific DCs. |
| `-hashes [LM:NT]` | Authenticate using NTLM hash (Pass-the-Hash). | Omit LM hash by starting with a colon: `-hashes :NTLM_HASH`. |
| `-k` | Use Kerberos authentication instead of NTLM. | Requires valid Kerberos ticket (`.ccache`) or ticket environment setup. |
| `-no-pass` | Skip password prompt. | Used with `-k` (Kerberos authentication via `.ccache`). |
| `-aesKey [hex]` | AES 128/256 key for Kerberos authentication. | Alternative to plaintext passwords or NTLM hashes. |
| `-target-ip [IP]` | Specifies target IP when target argument is a hostname. | Bypasses DNS resolution issues. |

---

## 3. Sub-Documentation Index & Categorization

Based on an audit of the official `examples/` directory, Impacket scripts are categorized into **4 dedicated sub-documentations**:

```text
                                  IMPACKET SUITE
                                        │
     ┌──────────────────────┬───────────┴───────────┬──────────────────────┐
     ▼                      ▼                       ▼                      ▼
┌──────────┐          ┌──────────┐            ┌──────────┐           ┌──────────┐
│  CAT 1   │          │  CAT 2   │            │  CAT 3   │           │  CAT 4   │
│ AD & Kerb│          │ Creds &  │            │ Remote   │           │ Relaying │
│ Attacks  │          │ Dumping  │            │ Execution│           │ & Servers│
└──────────┘          └──────────┘            └──────────┘           └──────────┘

```

### Category 1: Active Directory & Kerberos Attacks

* **Focus:** Identity abuse, Kerberos ticket manipulation, and AD enumeration.
* **Key Scripts:**
  * `GetUserSPNs.py` — Kerberoasting attack against service accounts.
  * `GetNPUsers.py` — AS-REP Roasting against accounts without pre-authentication.
  * `getTGT.py` / `getST.py` — Requesting Kerberos TGT and Service Tickets (TGS).
  * `findDelegation.py` — Enumerating unconstrained, constrained, and RBCD delegations.
  * `ticketer.py` — Golden/Silver Ticket creation.

### Category 2: Credential Extraction & Secrets Dumping

* **Focus:** Extracting stored hashes, keys, and security identifiers from local systems and Active Directory domain controllers.
* **Key Scripts:**
  * `secretsdump.py` — Remote SAM, LSA secrets, and `NTDS.dit` dumping.
  * `samrdump.py` — Dumping SAM users and groups via MSRPC.
  * `lookupsid.py` — SID brute-forcing and user enumeration.

### Category 3: Remote Execution & Lateral Movement

* **Focus:** Spawns interactive shells or executes commands on remote Windows hosts across different protocols.
* **Key Scripts:**
  * `wmiexec.py` — Semi-interactive shell via WMI (Stealthy, non-service based).
  * `psexec.py` — Full interactive shell via SMB/RPC service creation (`PSEXESVC`).
  * `smbexec.py` — Native shell via MSRPC service execution (no uploaded binary).
  * `atexec.py` — Task Scheduler (ATSVC) execution.

### Category 4: Protocol Relaying & Network Servers

* **Focus:** Man-in-the-Middle (MitM) positioning, protocol downgrade, authentication relaying, and rogue service hosting.
* **Key Scripts:**
  * `ntlmrelayx.py` — Comprehensive NTLM relay attack engine across SMB, HTTP, LDAP, MSSQL.
  * `smbserver.py` — Quick SMB server hosting for file exfiltration or hosting tools.
  * `krb5relay.py` — Kerberos relaying attacks.

---

## 4. General Best Practices & OpSec Considerations

1. **Prefer WMI/Task Scheduler over PsExec:** `psexec.py` uploads an executable binary and registers a Windows service, generating obvious Event ID 7045 logs. Use `wmiexec.py` or `atexec.py` for lower artifact footprints.
2. **Pass-the-Hash Syntax:** Always ensure the LM portion is omitted with a leading colon: `-hashes :31d6cfe0d16ae931b73c59d7e0c089c0`.
3. **Kerberos vs NTLM:** In environments with strong NTLM auditing or blocking, always append `-k` and use Kerberos authentication.
