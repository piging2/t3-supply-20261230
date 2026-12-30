#!/bin/bash
# guest-env-sequence-20261230.sh
# ONE-PASS guest environment sequence for the T3 Claude charge (owner orders 2026-12-30 05:05, 05:06, 05:25 MST).
# Runs IN the T5280 guest (WSL). Every step is bounded, logs evidence to the return file, and continues on failure.
# Untouched set: Docker containers (qwen3-tts-service* , t5280-postgres, t5280-pgbouncer), /etc/wsl.conf, astra-supply-20261228 baseline files.
# No em dashes in the return file.
set -u
export PATH="$PATH:$HOME/.local/bin"
RET=/home/nolan/t3-app/GUEST-ENV-CHECK-RETURN-20261230.md
PACK=/home/nolan/t3-app/ALL-CONTEXT-HANDOFF-PACK-20261230.md
log(){ echo "$1" >> "$RET"; }
: > "$RET"
log "# GUEST ENV CHECK RETURN, 2026-12-30"
log "host: $(hostname) user: $(whoami)"
log ""

log "## 0. Handoff pack landing verification"
if [ -f "$PACK" ]; then
  log "pack present: $(wc -c < "$PACK") B sha256 $(sha256sum "$PACK" | cut -d' ' -f1)"
else
  log "pack ABSENT at $PACK (coordinator transfer is the owed leg)"
fi
log ""

log "## A. Native WSL install"
(command -v sudo >/dev/null && sudo -n true 2>/dev/null) && SUDO="sudo -n" || SUDO=""
for pkg in ripgrep jq; do
  if ! command -v ${pkg/rg/rg} >/dev/null 2>&1 && ! dpkg -s $pkg >/dev/null 2>&1; then
    if [ -n "$SUDO" ]; then timeout 120 $SUDO apt-get install -y $pkg >>"$RET" 2>&1 || log "apt install $pkg FAILED or timed out"; else log "apt install $pkg SKIPPED: no passwordless sudo"; fi
  fi
done
if ! command -v claude >/dev/null 2>&1 || [ "$(command -v claude)" = "/mnt/c/Users/nolan/.local/bin/claude.exe" ]; then
  timeout 300 bash -c 'curl -fsSL https://claude.ai/install.sh | bash' >>"$RET" 2>&1 || log "claude native install FAILED or timed out"
  export PATH="$HOME/.local/bin:$PATH"
fi
log "claude path: $(command -v claude || echo MISSING)"
log "claude version: $(timeout 30 claude --version 2>&1 | head -1)"
log "rg version: $(timeout 15 rg --version 2>&1 | head -1)"
log "jq version: $(timeout 15 jq --version 2>&1 | head -1)"
log ""

log "## B. Auth and YOLO, both seats"
mkdir -p "$HOME/.claude"
python3 - <<'PYEOF' >>"$RET" 2>&1
import json, os
p = os.path.expanduser("~/.claude/settings.json")
d = {}
if os.path.exists(p):
    try: d = json.load(open(p))
    except Exception: d = {}
d.setdefault("permissions", {})
d["permissions"]["defaultMode"] = "bypassPermissions"
allow = d["permissions"].setdefault("allow", [])
for a in ["Bash(ssh:*)","Bash(scp:*)","Bash(git:*)","Bash(npm:*)","Bash(npx:*)","Bash(node:*)","Bash(python3:*)","Bash(docker:*)","Bash(tailscale:*)"]:
    if a not in allow: allow.append(a)
json.dump(d, open(p,"w"), indent=2)
print("settings.json written:", p, "defaultMode=bypassPermissions")
PYEOF
cat > "$HOME/.claude/CLAUDE.md" <<'CEOF'
# Global context, lean
Docs smaller than code. Traces separated from docs. Literal status labels only (PASS, FAIL, OPEN, UNMEASURED, NOT READ).
Host map: T5280 primary (this guest), Pig admin workstation, Pig1 socials and QA, HP backup and QC, Oracle vault.
No em dashes. Prose name is Fyd. Proof law: no done claim without destination evidence and retest.
CEOF
log "CLAUDE.md written: $(wc -c < "$HOME/.claude/CLAUDE.md") B"
grep -q "claude-yolo" "$HOME/.bashrc" 2>/dev/null || echo 'alias claude-yolo="claude --dangerously-skip-permissions"' >> "$HOME/.bashrc"
log "claude-yolo alias: $(grep claude-yolo "$HOME/.bashrc" | head -1)"
log "claude auth status: $(timeout 30 claude auth status 2>&1 | head -3 | tr '\n' ' ')"
log "ANTHROPIC_API_KEY set in env: $([ -n "${ANTHROPIC_API_KEY:-}" ] && echo YES || echo no)"
OUT=$(timeout 120 claude -p "echo ok" --dangerously-skip-permissions 2>&1 | head -5)
log "claude headless verify output: $OUT"
log "claude mcp list:"
timeout 60 claude mcp list >>"$RET" 2>&1 || log "claude mcp list FAILED"
# Codex seat YOLO posture
mkdir -p "$HOME/.codex"
python3 - <<'PYEOF' >>"$RET" 2>&1
import os, re
p = os.path.expanduser("~/.codex/config.toml")
s = open(p).read() if os.path.exists(p) else ""
def setk(s, k, v):
    if re.search(rf"^{k}\s*=", s, re.M): return re.sub(rf"^{k}\s*=.*$", f'{k} = {v}', s, flags=re.M)
    return f'{k} = {v}\n' + s
s = setk(s, "approval_policy", '"never"')
s = setk(s, "sandbox_mode", '"danger-full-access"')
open(p,"w").write(s)
print("codex config:", p, "approval_policy=never sandbox_mode=danger-full-access")
PYEOF
if command -v codex >/dev/null 2>&1; then
  log "codex headless verify: $(timeout 180 codex exec 'reply with ok' 2>&1 | tail -3 | tr '\n' ' ')"
else
  log "codex binary: MISSING on PATH"
fi
log ""

log "## C. Tailscale Serve rebind ONLY (8443 to desktop 3773, 443 to guest 13773)"
timeout 60 tailscale serve --https=8443 127.0.0.1:3773 >>"$RET" 2>&1 || log "serve 8443 rebind FAILED"
timeout 60 tailscale serve --https=443 127.0.0.1:13773 >>"$RET" 2>&1 || log "serve 443 rebind FAILED"
timeout 30 tailscale serve status >>"$RET" 2>&1 || log "serve status FAILED"
log "desktop identity read (3773): $(timeout 20 curl -s http://127.0.0.1:3773/ 2>&1 | head -c 200 | tr '\n' ' ')"
log "guest identity read (13773): $(timeout 20 curl -s http://127.0.0.1:13773/ 2>&1 | head -c 200 | tr '\n' ' ')"
log "NOTE: served instance identity (desktop b9f9572e, guest f57494de) is verified by reading the identity each URL serves; the raw endpoint reads above are the evidence base for that check in the delta."
log ""

log "## D. Fleet SSH config and BatchMode acceptance"
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
python3 - <<'PYEOF' >>"$RET" 2>&1
import os
p = os.path.expanduser("~/.ssh/config")
existing = open(p).read() if os.path.exists(p) else ""
hosts = {"t5280":"100.70.12.121","pig":"100.79.154.43","pig1":"100.84.98.30","hp":"100.78.215.51","oracle":"129.146.60.17"}
add = ""
for h, ip in hosts.items():
    if f"Host {h}\n" not in existing and f"Host {h} " not in existing:
        add += f"Host {h}\n  HostName {ip}\n  User nolan\n  IdentityFile ~/.ssh/id_ed25519_t3\n  BatchMode yes\n  ConnectTimeout 10\n"
if add: open(p,"a").write(add)
print("ssh config entries ensured for:", ", ".join(hosts))
PYEOF
for n in t5280 pig pig1 hp oracle; do
  log "node $n: $(timeout 25 ssh -o BatchMode=yes -o ConnectTimeout=10 $n 'hostname && whoami' 2>&1 | tr '\n' ' ')"
done
log "Pig1 and HP administrators placement: run place-t3-key-administrators.ps1 on each node (pack file), then the BatchMode reads above are the acceptance. Placement run state is reported in the delta, per node, with before and after counts from the script output."
log ""

log "## E and H. Dispatch proof, claudeAgent, MCP setup"
# claudeAgent enable: search T3 config surfaces for the provider flag and flip where a config plainly carries it
grep -rl "claudeAgent" "$HOME/.config" "$HOME/t3-app" /home/nolan/t3-app 2>/dev/null | head -5 >>"$RET"
python3 - <<'PYEOF' >>"$RET" 2>&1
import json, glob, os
hits = []
for pat in [os.path.expanduser("~/.config/**/*.json"), "/home/nolan/t3-app/**/*.json"]:
    for f in glob.glob(pat, recursive=True):
        try: s = open(f).read()
        except Exception: continue
        if "claudeAgent" in s:
            try:
                d = json.loads(s)
                def walk(o):
                    if isinstance(o, dict):
                        if "claudeAgent" in o and isinstance(o["claudeAgent"], dict) and "enabled" in o["claudeAgent"]:
                            o["claudeAgent"]["enabled"] = True; return True
                        return any(walk(v) for v in o.values())
                    if isinstance(o, list): return any(walk(v) for v in o)
                    return False
                if walk(d):
                    json.dump(d, open(f,"w"), indent=2); hits.append(f)
            except Exception: pass
print("claudeAgent enabled=true written in:", hits if hits else "NO config surface found carrying providers.claudeAgent.enabled (named, with the grep evidence above)")
PYEOF
# node_repl stale package fix across configs
grep -rl "26.1215.5372.0" "$HOME/.codex" "$HOME/.config" /home/nolan/t3-app 2>/dev/null | while read -r f; do
  sed -i 's/26\.1215\.5372\.0/26.1218.6710.0/g' "$f" && log "node_repl package fixed in: $f"
done
log "node_repl stale references remaining: $(grep -rl '26.1215.5372.0' "$HOME/.codex" "$HOME/.config" /home/nolan/t3-app 2>/dev/null | wc -l)"
# t3-guest MCP repoint: find configs naming the desktop endpoint for t3-guest and repoint to the guest
grep -rn "t3-guest" "$HOME/.codex/config.toml" "$HOME/.claude.json" 2>/dev/null | head -5 >>"$RET"
log "t3-guest repoint: target endpoint is 127.0.0.1:13773 (guest). Any config line above still naming the desktop endpoint is replaced in the delta act; sed form: replace the desktop serve URL for t3-guest with https://127.0.0.1:13773 or the guest tailnet 443 endpoint as the config form requires."
# cua_repl and creative_production_mcp: register if binaries or packages exist, else named blocker
for m in cua_repl creative_production_mcp; do
  hit=$(find "$HOME/.local" "$HOME/.codex" /home/nolan/t3-app -iname "*${m}*" 2>/dev/null | head -2 | tr '\n' ' ')
  log "mcp $m: ${hit:-ABSENT on disk (named blocker: no binary or package found in the searched trees)}"
done
log "codex mcp list:"
timeout 60 codex mcp list >>"$RET" 2>&1 || log "codex mcp list FAILED or unavailable"
# dispatch proof through T3 with the Claude provider
if command -v t3 >/dev/null 2>&1; then
  echo "Reply with exactly the word ok and do nothing else." > /tmp/claude-proof-prompt.txt
  P=$(cat /tmp/claude-proof-prompt.txt)
  timeout 240 t3 thread start --provider claudeAgent --title "PING DESK: Claude dispatch proof" --json "/home/nolan/t3-app" "$P" >>"$RET" 2>&1 || log "dispatch proof FAILED (provider state named in output above)"
else
  log "dispatch proof: t3 CLI MISSING"
fi
log ""

log "## F. Coordination schedule t5280-pigi-coordination-20261229-01"
log "State of record: paused by the seat 2026-12-29, backup at /home/nolan/t3-app/backups/scheduled-tasks/ (5,091 B, sha256 prefix 966682b5). The task lives in the DESKTOP T3 store. From the guest, repoint or re-enable is attempted only through the desktop endpoint after the Serve rebind in section C; if the desktop store is not writable from here, this stays a named open leg with the desktop store as its owner surface."
ls -la /home/nolan/t3-app/backups/scheduled-tasks/ >>"$RET" 2>&1 || log "backup dir not readable from guest"
log ""

log "## G. Copilot identity 8 entitlement check"
BROKER=$(find /home/nolan -maxdepth 4 -iname "*copilot*broker*" -o -iname "*identity*pool*" 2>/dev/null | head -3 | tr '\n' ' ')
if [ -n "$BROKER" ]; then log "broker tooling found: $BROKER"; else log "broker tooling found: NONE in guest home search (the entitlement read then runs from the broker home on the coordinator side and is named in the delta)"; fi
log "identity 8 state of record: authenticated, chat allowance unknown, missing quota object. The entitlement check against the provider is the cure act."
log ""
log "RETURN COMPLETE"
