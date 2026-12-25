---
nav_order: 3
---

# How to contribute

You only need a GitHub account. Everything can be done in the browser.
Pages are written in **English**.

## Fix an existing page

1. Click **Edit this page** at the bottom of the page.
2. If GitHub asks, click **Fork this repository**.
3. Edit the text, then click **Commit changes** or **Propose changes**.
4. Click **Create pull request** and describe your change.

The maintainers review every proposal. The site updates automatically after the
merge.

## Add a new tool

1. [Create a new file in `docs/tools/`](https://github.com/TheMatako/IPLS/new/main/docs/tools).
2. Name it after its Arch package, in lowercase, for example `nmap.md`.
3. Copy the [page template](#page-template) and replace everything in
   `[brackets]`.
4. Propose your changes as described above.

The navigation updates by itself.

## Fill in the template

- **Header (between the `---` lines):** `title` is the short name shown in the
  menu, `package` the exact Arch package name. Use the tags `red-team`,
  `blue-team`, or both, plus one or two topics such as `network` or `web`.
- **Sections:** keep their names and order, so that every page reads the same
  way.
- **Full Flag:** write the long form only if it does exactly the same thing as
  the short one. Otherwise write `N/A`.
- **Examples:** one is enough. Add a second one only if it shows a different use.
- **Rows and lines shown as examples:** replace them with those of your tool.

## Page template

````markdown
---
title: Tool Name
package: arch-package-name
summary: One line saying what the tool does
tags:
  - red-team
  - network
---

# [Tool Name] - Practical Usage Guide

## 1. Overview & Core Purpose

* **Category:** [e.g., Recon / Network Scanning, Web Injection, etc.]
* **Primary Objective:** [Brief 1-2 sentence description of what the tool does and when to use it.]
* **Typical Use Case:** [e.g., Identifying open ports during external penetration testing.]

---

## 2. Essential Parameters & Flags

Below are the most critical flags and options needed for day-to-day operations:

| Parameter / Flag | Full Flag | Description | Recommended Usage / Notes |
| :--- | :--- | :--- | :--- |
| `-p [ports]` | N/A | Specifies target ports or ranges. | Use `-p-` for all 65,535 ports. |
| `-sV` | N/A | Enables service version detection. | Useful for banner grabbing. |
| `-oA [file]` | N/A | Output results in all major formats. | Standard practice for logging. |
| `[Flag]` | `[--long-flag]` | [Description] | [Usage Tip] |

---

## 3. Practical Examples

### Example 1: [Scenario Title - e.g., Basic Service Enumeration]

#### Scenario

[Explain the goal of this command. e.g., Perform a fast scan against a target host to identify running services and versions.]

#### Command Input

```bash
[tool_name] -sC -sV -p 80,443 192.0.2.50
```

#### Command Breakdown

* `[tool_name]`: Base executable.
* `-sC`: Runs default enumeration scripts.
* `-sV`: Detects service/version info on open ports.
* `-p 80,443`: Targets HTTP and HTTPS services only.
* `192.0.2.50`: The target IP address.

#### Sample Output

```text
[Paste the sanitized output of the command here]
```

#### Output Analysis

* **Port status:** [e.g., Ports `80` and `443` are open.]
* **Service info:** [e.g., Web server runs `Apache httpd 2.4.41` on Ubuntu.]
* **Next Step:** [e.g., Proceed to web vulnerability scanning or directory fuzzing against port 80/443.]

---

### Example 2: [Scenario Title - e.g., Advanced Fuzzing / Authentication Spraying]

#### Scenario

[Describe the objective of this command.]

#### Command Input

```bash
[tool_name] --flag1 value1 --flag2 value2 http://target.example.org/FUZZ
```

#### Command Breakdown

* `--flag1 value1`: [Explanation]
* `--flag2 value2`: [Explanation]
* `http://target.example.org/FUZZ`: [Explanation of the positional argument or target]

#### Sample Output

```text
[Paste the sanitized output of the command here]
```

#### Output Analysis

* **Finding 1:** [Explain what key lines in the output mean.]
* **Finding 2:** [Highlight status codes, hashes, credentials, or vulnerabilities found.]

---

## 4. Key Considerations & Best Practices

* **Performance & Speed:** [Tips on tuning threads, timeouts, or rates.]
* **OpSec & Detection:** [Stealth tips or notes on noise level generated.]
* **Common Pitfalls:** [Known edge cases, false positives, or missing dependencies.]

---

## 5. Quick Cheat Sheet

```bash
# Basic usage / Fast run
[tool_name] [target_flag] 192.0.2.10

# Full enumeration with logging
[tool_name] [full_scan_flag] [output_flag] output.txt 192.0.2.10

# Silent / Low-noise mode
[tool_name] [low_noise_flag] 192.0.2.10
```

---

## 6. References

* [Official documentation](https://example.org/docs)
````

## Review criteria

- `[brackets]` placeholders are all replaced.
- Commands were run by the author, and the sample output comes from that run.
- Outputs are sanitized: real addresses, host names, and credentials are replaced.
- Examples use documentation addresses (`192.0.2.0/24`, `example.org`), never
  real targets.
- Commands containing double curly braces are mentioned in the Pull Request: the
  site generator needs them escaped.
- Text is written in your own words, with links to the sources.
