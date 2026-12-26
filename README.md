# scenario-rs

[![CI](https://github.com/st4s1k/scenario-rs/actions/workflows/ci.yml/badge.svg)](https://github.com/st4s1k/scenario-rs/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE-MIT)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE-APACHE)

> [!NOTE]
> **Archived:** This repository is no longer actively maintained. It is kept read-only as a reference implementation of a Rust workspace paired with Tauri v2, Angular, and Ratatui.

A TOML-driven SSH runner for executing sequential remote commands and SFTP file uploads on a single host, with GUI (Tauri + Angular), TUI (Ratatui), and CLI frontends.

## Workspace Layout

| Path | Crate / Package | Description |
|---|---|---|
| `core/` | `scenario-rs-core` | TOML config loading & parent inheritance, variable resolution, `russh`/`russh-sftp` execution, JSON Schema generation |
| `cli/` | `scenario-rs-cli` | Non-interactive command-line runner |
| `tui/` | `scenario-rs-tui` | Interactive terminal UI (Ratatui + Crossterm) |
| `gui/` | `scenario-rs-gui` | Desktop UI (Tauri v2 + Angular) |

## Limitations & Security

Before running `scenario-rs` against any real host, note these design limitations:

- **No SSH host-key verification:** The SSH client accepts any server host key without checking `known_hosts`. Do not use over untrusted networks.
- **Avoid plaintext passwords in TOML:** `[credentials]` values are literal (placeholders such as `{env:...}` are not expanded there). Prefer `private_key` (unencrypted OpenSSH key) or Unix `ssh-agent` over committing `password` fields.
- **No interactive `sudo` / PTY:** `[tasks.remote_sudo.*]` runs `command` verbatim over an SSH exec channel without allocating a PTY or prompting for a sudo password; privileged commands require `NOPASSWD` sudo or a privileged user.
- **Single-host sequential execution:** Scenarios target one server and run steps sequentially without command timeouts, output streaming, or cancellation.
- **Dynamic placeholders evaluate per task:** `{now}`, `{now:...}`, and `{uuid}` are re-evaluated each time a task resolves its command or path (not frozen once per run).
- **CLI exit status & dry-run:** `scenario-rs-cli` does not expose `--dry-run` and exits with status `0` even when connection or step execution fails.

## Configuration

Scenarios are defined in TOML files with optional single-chain `parent` inheritance. Authentication priority in `[credentials]` is `password` > `private_key` > Unix `ssh-agent`.

```toml
#:schema ./scenario-schema.json

[credentials]
username = "deploy"                          # automatically exposed as {username}
private_key = "/home/deploy/.ssh/id_ed25519" # optional; omit password & private_key to use ssh-agent

[server]
host = "app.example.com"           # required
port = 22                          # optional, default is 22

# Steps run in declaration order; each step references either `task` or `sequence`
[[steps]]
name = "upload_archive"
task = "upload_archive"

[[steps]]
name = "extract_release"
task = "extract_release"
on-fail = "rollback_steps"

[[steps]]
name = "restart"
sequence = "restart_and_verify"

# Reusable ordered lists of task names (usable in `[[steps]]` or `on-fail`)
[sequences]
restart_and_verify = ["restart_service", "check_health"]
rollback_steps = ["cleanup_release"]

# User-supplied runtime variables
[variables.required.app_archive]
label = "Application Archive"
file_picker = true

[variables.required.release_id]
label = "Release Timestamp"
default = "{now:YYYY-MM-DDTHHmmssZ}"
read_only = true

# Static or derived variables
[variables.defined]
app_name = "billing-api"
staging_dir = "/tmp/{app_name}-releases"
remote_app_path = "/opt/{app_name}"

# SFTP file upload tasks
[tasks.sftp_copy.upload_archive]
source = "{app_archive}"
destination = "{staging_dir}/{basename:app_archive}"
description = "Upload release archive"
error_message = "Failed to upload release archive"

# Remote SSH command tasks
[tasks.remote_sudo.extract_release]
command = "mkdir -p {remote_app_path} && tar -xzf {staging_dir}/{basename:app_archive} -C {remote_app_path}"
description = "Extract release archive"
error_message = "Failed to extract release archive"

[tasks.remote_sudo.restart_service]
command = "sudo systemctl restart {app_name}"
description = "Restart service"
error_message = "Failed to restart service"

[tasks.remote_sudo.check_health]
command = "systemctl is-active {app_name}"
description = "Verify service status"
error_message = "Service health check failed"

[tasks.remote_sudo.cleanup_release]
command = "rm -f {staging_dir}/{basename:app_archive}"
description = "Remove staged archive"
error_message = "Failed to clean up staged archive"
```

### Required Variables

Required variables are declared under `[variables.required.<name>]`:

| Field | Description | Default |
|---|---|---|
| `label` | User-facing label in TUI/GUI | variable name |
| `default` | Default value (supports placeholders) | empty |
| `read_only` | Hide/lock from editing in TUI/GUI | `false` |
| `file_picker` | Enable file picker in TUI/GUI | `false` |

### Placeholders & Modifiers

Variables are interpolated with `{variable_name}` syntax in defined variables, SFTP paths, and remote commands. Unresolved `{...}` patterns fail resolution.

#### Path Modifiers

| Modifier | Description | Example |
|---|---|---|
| `{basename:var}` | File name with extension | `/usr/src/app.jar` → `app.jar` |
| `{stem:var}` | File name without extension | `/usr/src/app.jar` → `app` |
| `{dir:var}` | Parent directory path | `/usr/src/app.jar` → `/usr/src` |
| `{ext:var}` | File extension only | `/usr/src/app.jar` → `jar` |
| `{abspath:var}` | Resolve to absolute path | `./config/app.yml` → `/home/deploy/projects/config/app.yml` |

#### System Context Modifiers

| Modifier | Description | Example |
|---|---|---|
| `{env:VAR_NAME}` | Host environment variable | `{env:USER}` → `deploy` |
| `{hostname}` | Machine network name | `build-host-01` |
| `{os}` | Operating system family | `linux`, `macos`, or `windows` |

#### Time & Uniqueness Modifiers

Time and UUID modifiers are evaluated dynamically on each placeholder resolution (each occurrence and each task resolution generates a fresh value).

| Modifier | Description | Example |
|---|---|---|
| `{uuid}` | Random v4 UUID | `f47ac10b-58cc-4372-a567-0e02b2c3d479` |
| `{now}` | Current local date-time (ISO 8601) | `2026-04-11T14:53:34+02:00` |
| `{now:YYYY-MM-DD}` | Custom date format | `2026-04-11` |
| `{now:HHmmss}` | Custom time format | `145334` |
| `{now:epoch}` | UNIX epoch (seconds) | `1775912014` |
| `{now:epoch_ms}` | UNIX epoch (milliseconds) | `1775912014000` |

**Format tokens:** `YYYY` (4-digit year), `YY` (2-digit year), `MM` (month), `DD` (day), `HH` (24h hour), `hh` (12h hour), `mm` (minute), `ss` (second), `SSS` (milliseconds), `Z` (timezone offset).

#### String Modifiers

| Modifier | Description | Example |
|---|---|---|
| `{uppercase:var}` | Convert to uppercase | `my_service` → `MY_SERVICE` |
| `{lowercase:var}` | Convert to lowercase | `My_Service` → `my_service` |
| `{base64:var}` | Base64 encode | `my_secret_token` → `bXlfc2VjcmV0X3Rva2Vu` |
| `{trim:var}` | Trim leading/trailing whitespace | `  my_app  ` → `my_app` |

### Inheritance

Child configs can inherit and override fields from a parent TOML file via `parent`:

```toml
# base.toml
[credentials]
username = "deploy"

[server]
host = "staging.example.com"
port = 22

[variables.required.app_name]
label = "Application Name"

[[steps]]
name = "deploy"
task = "deploy"

[tasks.remote_sudo.deploy]
command = "echo deploying {app_name}"
```

```toml
# service-one.toml
parent = "./base.toml"

[server]
host = "prod.example.com"

# Defining a variable in [variables.defined] satisfies and removes it from [variables.required]
[variables.defined]
app_name = "service-one"
```

### JSON Schema Validation

`scenario-schema.json` at the repository root is generated from the Rust config types. Add a `#:schema` directive on the first line of your TOML file for editor validation and completion (e.g., [Even Better TOML](https://marketplace.visualstudio.com/items?itemName=tamasfe.even-better-toml) or [taplo](https://taplo.tamasfe.dev/)):

```toml
#:schema ./scenario-schema.json
```

Regenerate it after changing config structs:

```sh
just schema > scenario-schema.json
```

## Interfaces

### GUI

Tauri v2 + Angular desktop frontend (`gui/`):

- **Config Loader & Persistence:** Select TOML scenarios and save/clear last-used config path and required values (`scenario-app-state.json`).
- **Required Variable Form:** Editable fields with native file pickers for `file_picker = true` variables.
- **Dry Run Toggle:** Simulated SSH/SFTP execution mode in the titlebar.
- **Execution Progress & Log:** Stepper showing running/completed/failed steps (including nested `on-fail` steps), SFTP transfer progress bars, and an execution log viewer with copy and clear actions.
- **Sidebar Inspector & Editor:** Inspect steps, edit tasks and defined variables in-memory, and save or discard changes back to the leaf TOML file.

### TUI

Interactive terminal interface (`tui/`):

```sh
scenario-rs-tui [--config-path <path-to-config.toml>]
```

| Screen | Key | Action |
|---|---|---|
| File Browser | `↑/↓` or `k/j` | Navigate entries |
| File Browser | `Enter` / `→` | Open directory or select file |
| File Browser | `Backspace` / `←` | Go to parent directory |
| File Browser | `Esc` | Cancel / quit |
| Variables | `Tab` / `Shift+Tab` / `↑/↓` | Navigate fields |
| Variables | `Ctrl+B` | Open file picker (`file_picker = true` fields) |
| Variables | `Ctrl+D` | Toggle dry run |
| Variables | `Enter` | Start execution |
| Variables | `Esc` / `Ctrl+Q` | Quit |
| Executing | `↑/↓` or `k/j` | Select step |
| Executing | `PgUp` / `PgDn` | Scroll step output |
| Executing | `q` / `Esc` | Quit |
| Done | `↑/↓` or `k/j`, `PgUp` / `PgDn` | Inspect steps and output |
| Done | `r` | Re-run same scenario |
| Done | `n` | Pick a new scenario |
| Done | `q` / `Esc` | Quit |

### CLI

Non-interactive command-line runner (`cli/`):

```text
Usage: scenario-rs-cli [OPTIONS] --config-path <TOML_FILE>

Options:
  -c, --config-path <TOML_FILE>                    Path to the TOML file containing the scenario configuration
  -l, --log-level <LOG_LEVEL>                      Log level for the application [default: INFO]
  -r, --required-variables <REQUIRED_VARIABLES>    Required variables in the format KEY=VALUE
  -h, --help                                       Print help
  -V, --version                                    Print version
```

Examples matching the configs in `example_configs/`:

```sh
# Standalone example
scenario-rs-cli -c ./example_configs/example-scenario.toml \
  -r local_jar_path=./target/app.jar

# Parent deploy config (requires service_name and local_jar_path)
scenario-rs-cli -c ./example_configs/deploy-scenario.toml \
  -r service_name=billing-api \
  -r local_jar_path=./target/billing-api.jar

# Inherited service config (service_name is defined in the child file) with debug logs
scenario-rs-cli -c ./example_configs/deploy-service-one.toml \
  -r local_jar_path=./target/service-one.jar \
  -l debug
```

## Building & Testing

Prerequisites: Rust stable toolchain, Node.js LTS (for `gui/`), and [just](https://github.com/casey/just) (optional task runner). On Linux, Tauri builds require `libwebkit2gtk-4.1-dev`, `libappindicator3-dev`, `librsvg2-dev`, and `patchelf`.

Run standard tests on any OS:

```sh
cargo test --workspace --locked
cd gui && npm ci && npx ng test --watch=false --browsers=ChromeHeadless
```

### `just` Recipes

| Command | Description |
|---|---|
| `just cli [args]` | Run CLI in development mode |
| `just tui [args]` | Run TUI in development mode |
| `just gui` | Run GUI in development mode |
| `just check` | Run `cargo check` on the workspace |
| `just build` / `just build-release` | Build Rust workspace (debug / release) |
| `just tui-build` | Build TUI (release) |
| `just tauri-build-debug` / `just tauri-build` | Build Tauri GUI bundle (debug / release) |
| `just build-all` / `just build-all-release` | Build Rust workspace + GUI bundle |
| `just test` | Run Rust coverage via [cargo-tarpaulin](https://github.com/xd009642/tarpaulin) (Linux) |
| `just ng-test` | Run Angular unit tests with coverage |
| `just test-scenarios [args]` | Run Docker-backed SSH integration scenarios (`example_configs/test-scenarios/`) |
| `just test-all` / `just verify` | Run coverage tests / full verification |
| `just schema` | Print generated JSON Schema to stdout |
| `just version` / `just bump-version x.y.z` | Show or bump workspace version |

## License

Licensed under either of [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE), at your option.
