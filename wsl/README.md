# WSL Environment Setup

Two-level guide for setting up a professional DevOps environment on Windows 11 with WSL2.

## Level 1 — Windows / PowerShell

These steps run on the **Windows host**.

### 1.1 Install WSL2 + Ubuntu

If WSL is not yet installed:

```powershell
wsl --install -d Ubuntu
```

After installation, reboot and set your Unix username/password on first launch.

Verify:

```powershell
wsl -l -v
# Should show Ubuntu with VERSION 2
```

### 1.2 Enable Docker Desktop WSL Integration

> This is a **manual GUI step** — it cannot be scripted.

1. Open **Docker Desktop** → Settings → Resources → **WSL Integration**
2. Toggle **Enable integration with my default WSL distro**
3. Toggle the switch next to **Ubuntu**
4. Click **Apply & Restart**

After Docker restarts, open a WSL terminal and verify:

```bash
docker run hello-world
```

## Level 2 — Linux / Bash (inside WSL)

All remaining setup is handled by the bootstrap script.

### Run the bootstrap

```bash
# Clone the toolbox (if not already cloned)
git clone https://github.com/ddeer1109/devops-toolbox.git ~/devops-toolbox

# Run the bootstrap script
chmod +x ~/devops-toolbox/wsl/bootstrap.sh
~/devops-toolbox/wsl/bootstrap.sh
```

The script is **idempotent** — safe to re-run at any time. It will:

- Update system packages
- Install essential tools: `unzip`, `htop`, `tree`, `jq`
- Configure Git identity and aliases

#### Optional: Zsh

To also install Zsh, Oh My Zsh, and zsh-autosuggestions:

```bash
~/devops-toolbox/wsl/bootstrap.sh --with-zsh
```

> Zsh is great on a personal workstation but won't be available on most servers/containers.
> All scripts in this repo use `#!/usr/bin/env bash` for portability.

See [bootstrap.sh](bootstrap.sh) for details.

### Post-bootstrap

Verify everything works:

```bash
git s                 # alias for: git status
git lg                # alias for: pretty log
jq --version
docker run hello-world
```

## Additional Setup Scripts

### Java (JDK 17 + 21 + Maven)

Installs OpenJDK from Ubuntu repos with `update-alternatives` for version switching.

```bash
sudo ./wsl/setup-java.sh                    # JDK 17 (default) + 21 + Maven
sudo ./wsl/setup-java.sh --jdk 21           # Only JDK 21
sudo ./wsl/setup-java.sh --default 21       # Both JDKs, default to 21
```

Switch versions any time:
```bash
sudo update-alternatives --config java
```

### Python (pip + venv + pipx)

Ubuntu 24.04 ships Python 3.12 but without pip. This adds the dev tooling.

```bash
sudo ./wsl/setup-python.sh
```

Each project should use its own venv:
```bash
python3 -m venv .venv && source .venv/bin/activate
```

### Mount pCloud Drive

pCloud uses a virtual drive (default `P:`) that WSL doesn't auto-mount. Two options:

**Recommended (auto-mount at WSL boot):** add an `/etc/fstab` entry. With `systemd=true` in `/etc/wsl.conf` the mount happens during init, before any user shell — no sudo prompt in the normal flow. See [`fstab-pcloud.recipe.md`](fstab-pcloud.recipe.md).

**First-time setup / manual remount:**

```bash
sudo ./wsl/mount-pcloud.sh        # Mounts P: at /mnt/p
sudo ./wsl/mount-pcloud.sh Q      # Custom drive letter
```

After mounting, pCloud files are at `/mnt/p/`. Useful for cross-workspace data portability.

## WSL pipeline bootstrap pattern

For machines that need "open WSL → mount vault → start background services and post-tasks unattended," combine these pieces from this folder:

| Piece | Role |
|---|---|
| `fstab-pcloud.recipe.md` | One-line `/etc/fstab` entry — mounts the vault at WSL boot |
| [`wait-for-docker.sh`](wait-for-docker.sh) | Polls `docker info` with timeout — for projects that need Docker before they can start |
| [`bashrc-snippet.sh`](bashrc-snippet.sh) | Source from `~/.bashrc` — handles mount fallback + lock'd background invocation of a bootstrap command |
| [`run-boot-hooks.sh`](run-boot-hooks.sh) | The bootstrap command: runs every executable in `~/.config/wsl-bootstrap/boot.d/` once, in name order, with a per-hook timeout and an ALERT line on failure |

`bashrc-snippet.sh` is parameterized via env vars (`WSL_BOOTSTRAP_VAULT_MOUNT`, `WSL_BOOTSTRAP_PROJECT_CMD`, etc.) so any project can plug in. See the snippet header for the full env-var contract and an example `~/.bashrc` block.

Point `WSL_BOOTSTRAP_PROJECT_CMD` at `run-boot-hooks.sh` and give each project one or more hooks in `boot.d/`. A hook returns quickly; a service that needs Docker starts itself in the background and calls `wait-for-docker.sh` there, so a slow Docker Desktop delays only that service.

**Reference implementation:** [`kafka-streams-learning/scripts/wsl_bootstrap.sh`](https://github.com/ddeer1109/kafka-streams-learning) — `bot`, `pipeline` and `digest` subcommands, each wrapped in its own hook. Only `pipeline` waits for Docker; the voice bot and the digest start as soon as the vault is mounted.

### Why this split?

The mount, the docker wait, and the lock'd background pattern are **WSL-generic** — every WSL pipeline project will need them. Project-specific orchestration (which `docker-compose` to start, which Python script to run for post-tasks) is **per-project**. Keeping them separate means a new project gets the boot story for free and only writes the small project-specific glue.

The first version ran one project script that waited for Docker before doing anything else, so services that never touch Docker (a sync job, a local web page) did not start when Docker Desktop was slow or off. One hook per service, each waiting only for what it needs, removes that coupling.

### Common failure modes

| Symptom | Likely cause | Fix |
|---|---|---|
| Sudo password prompt on every shell open | fstab entry missing or syntax error | Apply `fstab-pcloud.recipe.md` and run `sudo mount -a` |
| Bootstrap fires but hangs invisibly | Sudo prompt in a hidden (server-side) shell | Always pair this snippet with fstab — keeps the mount fast and visible-prompt-free |
| A service starts only after Docker is up, though it doesn't use Docker | It waits inside a hook that also waits for Docker | Give it its own hook; only the Docker-dependent hook calls `wait-for-docker.sh`, in the background |
| Lock file persists across `wsl --shutdown` | `/tmp` is ext4 (not tmpfs) on this WSL | Snippet's stale-lock detection (mtime vs `/proc/1`) handles this automatically |

### VS Code Extensions

Installs a curated set of extensions for the WSL dev workflow (Java/Spring, Docker, Kafka, Git, YAML).

```bash
./wsl/setup-vscode.sh             # Install all extensions
./wsl/setup-vscode.sh --list-only # Preview what would be installed
```

Requires VS Code to be connected to WSL first (the `code` CLI must be available).

### Windows Side (PowerShell)

Installs dev tools on the Windows host via `winget` (JDK, Python, VS Code, Docker Desktop, pCloud, Git, Maven).

```powershell
# Run in PowerShell as Administrator
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser
.\wsl\setup-windows.ps1
```
