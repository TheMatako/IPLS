---
title: cURL
package: curl
summary: Transfer data to or from a server over HTTP, HTTPS and many other protocols
aliases:
  - curl
tags:
  - red-team
  - blue-team
  - network
---

# cURL - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** Network / Web Client
* **Primary Objective:** Transfer data to or from a server using URL syntax, supporting HTTP(S), FTP and many other protocols.
* **Typical Use Case:** Probing web services, calling REST APIs, downloading files, and scripting authenticated requests during web assessments.

---

## 2. Essential Parameters & Flags

Below are the key options from the official cURL manual.

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| :--- | :--- | :--- | :--- |
| `-X` | `--request` | Sets the HTTP method (`GET`, `POST`, `PUT`, `DELETE`). | Often implied: `-d` already forces `POST`. |
| `-d` | `--data` | Sends a request body. | Use `@file` to read the body from a file. |
| `-H` | `--header` | Adds a request header. | Repeat for several headers (e.g. `Content-Type`). |
| `-o` | `--output` | Writes output to a file. | `-O` keeps the remote file name instead. |
| `-L` | `--location` | Follows HTTP redirects. | Essential when a URL answers with `3xx`. |
| `-I` | `--head` | Fetches headers only (`HEAD`). | Quick way to inspect status and server banners. |
| `-s` | `--silent` | Hides the progress meter and errors. | Pair with `-S` to keep error messages. |
| `-u` | `--user` | Supplies credentials (`user:password`). | Used for HTTP Basic/Digest authentication. |
| `-f` | `--fail` | Returns a non-zero exit code on HTTP errors. | Useful in scripts to detect `4xx`/`5xx`. |
| `-k` | `--insecure` | Skips TLS certificate verification. | Lab use only; never against production. |
| `-A` | `--user-agent` | Sets the `User-Agent` string. | Blends requests in or tags your traffic. |

---

## 3. Practical Examples

### Example 1: Calling a JSON REST API

#### Scenario

Send an authenticated `POST` with a JSON body to an API endpoint and inspect the response.

#### Command Input

```bash
curl -X POST https://192.0.2.10/api/login \
  -H "Content-Type: application/json" \
  -d '{"user":"alice","pass":"example"}'
```

#### Command Breakdown

* `curl`: Base executable.
* `-X POST`: Uses the HTTP `POST` method.
* `https://192.0.2.10/api/login`: Target endpoint.
* `-H "Content-Type: application/json"`: Declares a JSON body.
* `-d '{...}'`: The JSON request body.

#### Sample Output

```text
{"token":"eyJhbGciOi...","expires_in":3600}
```

Illustrative output: the response depends on the API.

#### Output Analysis

* **Success:** The server returned a session token.
* **Next step:** Reuse the token in an `Authorization: Bearer` header with `-H`.

---

### Example 2: Inspecting Headers and Following Redirects

#### Scenario

Check the status code and server headers of a site, following any redirect.

#### Command Input

```bash
curl -I -L https://192.0.2.20
```

#### Command Breakdown

* `-I`: Requests headers only (`HEAD`).
* `-L`: Follows redirects to the final destination.
* `https://192.0.2.20`: Target URL.

#### Sample Output

```text
HTTP/1.1 301 Moved Permanently
Location: https://192.0.2.20/home

HTTP/1.1 200 OK
Server: nginx
Content-Type: text/html
```

Illustrative output: headers depend on the server.

#### Output Analysis

* **Redirect chain:** The first response (`301`) points to `/home`, then `200 OK`.
* **Fingerprinting:** The `Server` header reveals the web server in use.

---

## 4. Key Considerations & Best Practices

* **Quoting:** Wrap URLs and data containing `&`, `?` or special characters in single quotes to avoid shell expansion.
* **TLS verification:** Avoid `-k` outside controlled labs; it disables certificate checks and hides machine-in-the-middle attacks.
* **Scripting:** Combine `-s -S -f` for quiet scripts that still fail on HTTP errors.
* **Sensitive data:** Credentials passed with `-u` or in the URL may appear in shell history and process lists; prefer `-H` with a token or `--netrc`.

---

## 5. Quick Cheat Sheet

```bash
# Download a file, keeping its remote name, following redirects
curl -LO https://192.0.2.10/file.tar.gz

# GET with a bearer token
curl -H "Authorization: Bearer TOKEN" https://192.0.2.10/api/me

# POST form data
curl -d "user=alice&pass=example" https://192.0.2.10/login

# Show only the HTTP status code
curl -s -o /dev/null -w "%{http_code}\n" https://192.0.2.10
```

---

## 6. References

* [cURL manual (man page)](https://curl.se/docs/manpage.html)
* [Everything curl](https://everything.curl.dev/)
