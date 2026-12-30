---
title: OpenVPN
package: openvpn
summary: Establish TLS-based VPN tunnels as a client or server
aliases:
  - openvpn
tags:
  - network
---

# OpenVPN - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** VPN / Secure Tunneling
* **Primary Objective:** Create encrypted point-to-point or site-to-site tunnels using TLS and the OpenSSL library.
* **Typical Use Case:** Connecting to a remote lab or assessment network from a provided `.ovpn` profile.

---

## 2. Essential Parameters & Flags

Most client use is driven by a single profile file passed to `--config`.

| Parameter / Flag | Description | Recommended Usage / Notes |
| :--- | :--- | :--- |
| `--config file` | Reads options from a file (one per line, `--` removed). | `openvpn file.ovpn` is shorthand for `--config file.ovpn`. |
| `--client` | Client helper, equivalent to `--pull` plus `--tls-client`. | Usually already set inside provided profiles. |
| `--remote host [port] [proto]` | VPN server address, optional port and protocol. | e.g. `--remote 192.0.2.10 1194 udp`. |
| `--proto udp\|tcp` | Transport protocol of the tunnel. | Must match the server. |
| `--dev tun\|tap` | Virtual device: routed (`tun`) or bridged (`tap`). | `tun` is the common choice. |
| `--ca file` | Trusted CA certificate. | Verifies the server certificate. |
| `--cert file` / `--key file` | Client certificate and private key. | Used for certificate-based authentication. |
| `--auth-user-pass [file]` | Username/password auth; optional file (two lines). | Without a file, prompts on the console. |
| `--daemon [name]` | Runs OpenVPN in the background. | Optional program name for the system log. |
| `--verb n` | Log verbosity level (default 1). | `--verb 3` is a good troubleshooting level. |

---

## 3. Practical Examples

### Example 1: Connecting with a Provided Profile

#### Scenario

Join a lab network using a `.ovpn` profile supplied by the platform.

#### Command Input

```bash
sudo openvpn --config lab.ovpn
```

#### Command Breakdown

* `sudo`: Required to create the virtual interface and routes.
* `openvpn`: Base executable.
* `--config lab.ovpn`: Loads every setting (remote, certificates, protocol) from the profile.

#### Sample Output

```text
OpenVPN 2.6.x ... library versions: OpenSSL ...
TCP/UDP: Preserving recently used remote address: [AF_INET]192.0.2.10:1194
TUN/TAP device tun0 opened
Initialization Sequence Completed
```

Illustrative output: lines depend on the profile and server.

#### Output Analysis

* **Success marker:** `Initialization Sequence Completed` means the tunnel is up.
* **Interface:** A new `tun0` device carries the VPN traffic; check it with `ip addr`.

---

### Example 2: Explicit Client Without a Profile

#### Scenario

Connect by passing the server and certificate files directly, with credentials from a file, and run in the background.

#### Command Input

```bash
sudo openvpn --client --dev tun --proto udp \
  --remote 192.0.2.10 1194 \
  --ca ca.crt --cert client.crt --key client.key \
  --auth-user-pass creds.txt --daemon --verb 3
```

#### Command Breakdown

* `--client`: Enables client mode (`--pull` + `--tls-client`).
* `--dev tun --proto udp`: Routed tunnel over UDP.
* `--remote 192.0.2.10 1194`: Server address and port.
* `--ca / --cert / --key`: Trust anchor and client credentials.
* `--auth-user-pass creds.txt`: Reads username and password from a file.
* `--daemon --verb 3`: Backgrounds the process with moderate logging.

#### Sample Output

```text
Initialization Sequence Completed
```

Illustrative output: see the system log when running with `--daemon`.

#### Output Analysis

* **Backgrounded:** With `--daemon`, follow progress in the system journal rather than the terminal.
* **Credentials file:** `creds.txt` holds the username and password on two lines; protect it with strict permissions.

---

## 4. Key Considerations & Best Practices

* **Privileges:** Creating the `tun`/`tap` device and routes needs root (or the right capabilities).
* **Secrets:** Keep private keys and `--auth-user-pass` files readable only by their owner (`chmod 600`).
* **Protocol/port match:** `--proto` and the port must match the server, or the handshake never completes.
* **Verification:** Never disable certificate verification to "make it work"; a missing `--ca` match means the server is not trusted.

---

## 5. Quick Cheat Sheet

```bash
# Connect using a profile (shorthand form)
sudo openvpn lab.ovpn

# Connect with verbose logging for troubleshooting
sudo openvpn --config lab.ovpn --verb 4

# Run a connection in the background
sudo openvpn --config lab.ovpn --daemon

# Check the VPN interface and routes once connected
ip addr show tun0
ip route
```

---

## 6. References

* [OpenVPN 2.6 reference manual](https://openvpn.net/community-resources/reference-manual-for-openvpn-2-6/)
* [openvpn(8) manual](https://manpages.debian.org/bookworm/openvpn/openvpn.8.en.html)
