#!/usr/bin/env bash
# Run every executable in a hooks directory once, in name order (run-parts style).
#
# Meant as WSL_BOOTSTRAP_PROJECT_CMD for bashrc-snippet.sh: the snippet fires it once per WSL
# session, this script decides what to start. It waits for nothing itself — a hook that needs
# Docker waits for it on its own (see wait-for-docker.sh), so one slow dependency never holds
# back the others.
#
# Hook contract:
#   - executable file in the hooks dir; `chmod -x` disables it
#   - returns quickly: long-running services are started with `setsid nohup … &`
#   - exit != 0 → ALERT line in the log (and in the alerts file, if set)
#   - stdout/stderr go to the log
#
# Env (all optional):
#   WSL_BOOTSTRAP_HOOKS_DIR  default ~/.config/wsl-bootstrap/boot.d
#   WSL_BOOTSTRAP_LOG        default ~/.local/state/wsl-bootstrap.log
#   WSL_BOOTSTRAP_ALERTS     file that also gets ALERT lines (e.g. one you check every session)
#   WSL_BOOT_HOOK_TIMEOUT    seconds per hook before it is killed, default 120

set -u

HOOKS_DIR="${WSL_BOOTSTRAP_HOOKS_DIR:-$HOME/.config/wsl-bootstrap/boot.d}"
LOG="${WSL_BOOTSTRAP_LOG:-$HOME/.local/state/wsl-bootstrap.log}"
ALERTS="${WSL_BOOTSTRAP_ALERTS:-}"
TIMEOUT="${WSL_BOOT_HOOK_TIMEOUT:-120}"
mkdir -p "$(dirname "$LOG")"

log() { printf '[%s] %s\n' "$(date -Iseconds)" "$*" >> "$LOG"; }
alert() {
    log "ALERT: $*"
    [ -n "$ALERTS" ] && printf '[%s] ALERT: %s\n' "$(date -Iseconds)" "$*" >> "$ALERTS"
    return 0
}

# One run at a time (e.g. a manual re-run while the boot run is still going).
exec 9> "$(dirname "$LOG")/.wsl-boot-hooks.lock"
if ! flock -n 9; then
    log "boot hooks already running; skipped"
    exit 0
fi

# The run is usually fired from an IDE terminal. Its askpass helper and IPC sockets die with the
# IDE window, so services started from here must not inherit them.
unset GIT_ASKPASS SSH_ASKPASS
for v in ${!VSCODE_@}; do unset "$v"; done

log "=== boot hooks begin ($HOOKS_DIR) ==="
if [ ! -d "$HOOKS_DIR" ]; then
    log "no hooks dir; nothing to do"
    exit 0
fi

for hook in "$HOOKS_DIR"/*; do
    [ -f "$hook" ] && [ -x "$hook" ] || continue
    name=$(basename "$hook")
    start=$SECONDS
    log "hook $name..."
    # 9>&- : background services must not keep the run lock alive.
    timeout "$TIMEOUT" "$hook" 9>&- >> "$LOG" 2>&1 < /dev/null
    rc=$?
    if [ "$rc" -eq 124 ]; then
        alert "boot hook $name timed out after ${TIMEOUT}s. Check $LOG"
    elif [ "$rc" -ne 0 ]; then
        alert "boot hook $name failed (exit $rc). Check $LOG"
    else
        log "hook $name ok ($((SECONDS - start))s)"
    fi
done

log "=== boot hooks done ==="
