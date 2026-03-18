#!/usr/bin/env bash
# portal-claw launch.sh
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
MLX_PORT=8081
MLX_PID_FILE="$SCRIPT_DIR/.mlx.pid"
OLLAMA_PORT=11434
COMFYUI_PORT=8188
LOG_DIR="$SCRIPT_DIR/logs"
mkdir -p "$LOG_DIR"
[ -f .env ] && set -a && source .env && set +a
[ -f .env.secrets ] && set -a && source .env.secrets && set +a
log()  { echo "[$(date '+%H:%M:%S')] $*"; }
err()  { echo "[$(date '+%H:%M:%S')] ERROR: $*" >&2; }
warn() { echo "[$(date '+%H:%M:%S')] WARN:  $*"; }
_check_port() { lsof -ti tcp:"$1" 2>/dev/null | head -1; }
_wait_for_http() {
    local url=$1 name=$2 max_wait=${3:-60} elapsed=0
    log "Waiting for $name ($url)..."
    while ! curl -sf "$url" >/dev/null 2>&1; do
        sleep 2; elapsed=$((elapsed + 2))
        [ $elapsed -ge $max_wait ] && { err "$name not ready after ${max_wait}s"; return 1; }
    done
    log "$name ready"
}
_check_secrets() {
    local missing=0
    for var in WEBUI_SECRET_KEY MCPO_API_KEY OPENWEBUI_API_KEY; do
        local val="${!var:-}"
        if [ -z "$val" ] || [[ "$val" == REPLACE_WITH* ]]; then
            err "Secret not configured: $var (edit .env.secrets)"
            missing=$((missing + 1))
        fi
    done
    # Minimum length check: WEBUI_SECRET_KEY must be at least 32 characters
    local key_val="${WEBUI_SECRET_KEY:-}"
    if [ -n "$key_val" ] && [[ "$key_val" != REPLACE_WITH* ]] && [ "${#key_val}" -lt 32 ]; then
        err "WEBUI_SECRET_KEY is too short (${#key_val} chars, minimum 32). Generate: openssl rand -hex 32"
        missing=$((missing + 1))
    fi
    [ $missing -gt 0 ] && { err "Fix $missing secret(s) before starting."; exit 1; }
}
_start_mlx() {
    if _check_port $MLX_PORT; then
        log "mlx_lm.server already on :$MLX_PORT"
        return 0
    fi
    # Import check — not command -v (portal-5 lesson: command -v misses venv installs)
    if ! python3 -c "import mlx_lm" 2>/dev/null; then
        err "mlx_lm not importable. Install: pip install mlx-lm"
        return 1
    fi
    local model
    model=$(python3 -c "
import yaml, sys
try:
    with open('models.yaml') as f:
        d = yaml.safe_load(f)
    print(d['mlx']['default_model'])
except Exception:
    print('mlx-community/Qwen3-Coder-Next-4bit')
" 2>/dev/null)
    log "Starting mlx_lm.server with $model"
    nohup python3 -m mlx_lm.server \
        --model "$model" \
        --port $MLX_PORT \
        --log-level WARNING \
        > "$LOG_DIR/mlx.log" 2>&1 &
    echo $! > "$MLX_PID_FILE"
    _wait_for_http "http://localhost:$MLX_PORT/v1/models" "mlx_lm.server" 120
}
_stop_mlx() {
    if [ -f "$MLX_PID_FILE" ]; then
        local pid; pid=$(cat "$MLX_PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            log "Stopping mlx_lm.server (PID $pid)"
            kill -SIGTERM "$pid" 2>/dev/null || true
            sleep 3
            kill -9 "$pid" 2>/dev/null || true
        fi
        rm -f "$MLX_PID_FILE"
    fi
    local leftover; leftover=$(_check_port $MLX_PORT || true)
    [ -n "$leftover" ] && { warn "Killing stale process on :$MLX_PORT"; kill -9 "$leftover" 2>/dev/null || true; }
    log "mlx_lm.server stopped"
}
_pull_mlx_models() {
    log "=== Pulling MLX models ==="
    # Import check — not command -v (portal-5 lesson)
    if ! python3 -c "import huggingface_hub" 2>/dev/null; then
        err "huggingface_hub not installed. Run: pip install huggingface_hub"
        return 1
    fi
    python3 - << 'PYEOF'
import yaml, subprocess, sys
with open("models.yaml") as f:
    config = yaml.safe_load(f)
mlx = config.get("mlx", {})
max_gb = mlx.get("max_size_gb", 60)
ok = skipped = failed = 0
for model in mlx.get("models", []):
    name = model["id"]
    size_gb = model.get("size_gb", 0)
    if size_gb > max_gb:
        print(f"SKIP {name} ({size_gb}GB > {max_gb}GB limit)")
        skipped += 1
        continue
    print(f"Pulling {name} ({size_gb}GB)...")
    # stderr NOT suppressed — errors must be visible (portal-5 lesson: 2>/dev/null masks failures)
    result = subprocess.run(["huggingface-cli", "download", name], timeout=3600)
    if result.returncode != 0:
        print(f"  ERROR: {name} failed (exit {result.returncode})", file=sys.stderr)
        failed += 1
    else:
        print(f"  OK: {name}")
        ok += 1
print(f"\nMLX: {ok} pulled, {skipped} skipped, {failed} failed")
if failed: sys.exit(1)
PYEOF
}
_pull_ollama_models() {
    log "=== Pulling Ollama models ==="
    if ! command -v ollama &>/dev/null; then
        err "Ollama not installed: brew install ollama"
        return 1
    fi
    python3 - << 'PYEOF'
import yaml, subprocess, sys
with open("models.yaml") as f:
    config = yaml.safe_load(f)
ok = failed = 0
for model in config.get("ollama", {}).get("models", []):
    tag = model["tag"]
    print(f"Pulling {tag}...")
    result = subprocess.run(["ollama", "pull", tag], timeout=3600)
    if result.returncode != 0:
        print(f"  ERROR: {tag} failed", file=sys.stderr)
        failed += 1
    else:
        print(f"  OK: {tag}")
        ok += 1
print(f"\nOllama: {ok} pulled, {failed} failed")
if failed: sys.exit(1)
PYEOF
}
_register_mcpo() {
    log "Checking MCPO registration..."
    local owui_url="http://localhost:3000"
    _wait_for_http "$owui_url/health" "OpenWebUI" 120 || return 1
    # GET first — idempotent check before attempting registration
    local existing
    existing=$(curl -sf \
        -H "Authorization: Bearer ${OPENWEBUI_API_KEY}" \
        "$owui_url/api/v1/tools/servers" 2>/dev/null || echo "[]")
    if echo "$existing" | python3 -c "
import sys, json
try:
    servers = json.load(sys.stdin)
    exit(0 if any('8000' in str(s) for s in servers) else 1)
except: exit(1)
" 2>/dev/null; then
        log "MCPO already registered"
        return 0
    fi
    log "Registering MCPO..."
    local result http_code attempt=0 max_attempts=3 delay=5
    while [ $attempt -lt $max_attempts ]; do
        result=$(curl -sf -w "\n%{http_code}" -X POST \
            "$owui_url/api/v1/tools/connection/add" \
            -H "Authorization: Bearer ${OPENWEBUI_API_KEY}" \
            -H "Content-Type: application/json" \
            -d "{\"url\":\"http://host.docker.internal:8000\",\"key\":\"${MCPO_API_KEY}\",\"name\":\"portal-claw MCP Tools\"}" \
            2>/dev/null || echo -e "\n000")
        http_code=$(echo "$result" | tail -1)
        case "$http_code" in
            200|201)
                log "MCPO registered"
                return 0
                ;;
            409)
                log "MCPO already registered (409)"
                return 0
                ;;
            000)
                attempt=$((attempt + 1))
                [ $attempt -lt $max_attempts ] && { warn "MCPO registration connection failed (attempt $attempt/$max_attempts), retrying in ${delay}s..."; sleep $delay; delay=$((delay * 2)); }
                ;;
            *)
                warn "MCPO registration returned HTTP $http_code"
                break
                ;;
        esac
    done
    warn "MCPO registration failed after $max_attempts attempts — tool integration may not work"
    warn "Manual fix: Admin > Tool Servers > Add: http://host.docker.internal:8000"
    warn "Use MCPO_API_KEY from .env.secrets"
}
cmd_setup() {
    log "=== portal-claw setup ==="
    [ ! -f .env ] && cp .env.example .env && log "Created .env"
    if [ ! -f .env.secrets ]; then
        cp .env.secrets.example .env.secrets
        err ".env.secrets created — EDIT IT before running 'up'"
        err "Set: WEBUI_SECRET_KEY, MCPO_API_KEY, OPENWEBUI_API_KEY, BRAVE_API_KEY"
        exit 1
    fi
    mkdir -p "${FILESYSTEM_ALLOWED_PATH:-$HOME/portal-claw-workspace}"
    log "Workspace: ${FILESYSTEM_ALLOWED_PATH:-$HOME/portal-claw-workspace}"
    for dep in ollama uv node; do
        command -v "$dep" &>/dev/null && log "  $dep: OK" || warn "  $dep: missing — brew install $dep"
    done
    python3 -c "import mlx_lm" 2>/dev/null && log "  mlx_lm: OK" || warn "  mlx_lm: missing — pip install mlx-lm"
    python3 -c "import huggingface_hub" 2>/dev/null && log "  huggingface_hub: OK" || warn "  huggingface_hub: missing — pip install huggingface_hub"
    log "Setup complete. Edit .env.secrets, then: ./launch.sh pull && ./launch.sh up"
}
cmd_up() {
    _check_secrets
    log "=== portal-claw starting ==="
    if ! _check_port $OLLAMA_PORT; then
        log "Starting Ollama..."
        brew services start ollama
        _wait_for_http "http://localhost:$OLLAMA_PORT/api/tags" "Ollama" 30
    fi
    _start_mlx
    log "Starting Docker services (building if needed)..."
    docker compose up -d --build
    sleep 10
    _register_mcpo
    log ""
    log "=== portal-claw is up ==="
    log "  OpenWebUI:   http://localhost:3000"
    log "  MCPO docs:   http://localhost:8000/docs  (auth required)"
    log "  Qdrant:      http://localhost:6333/dashboard"
    log "  claw-daemon: http://localhost:8888/health"
    log "  MLX:         http://localhost:$MLX_PORT/v1/models"
    log ""
    log "First run: create admin at http://localhost:3000"
    log "Then: Admin > Functions > Add Function → persona_router.py (type: Filter)"
}
cmd_down() {
    log "=== portal-claw stopping ==="
    _stop_mlx
    docker compose down
    log "=== portal-claw stopped ==="
}
cmd_restart() { cmd_down; sleep 2; cmd_up; }
cmd_status() {
    echo "── Native ────────────────────────────────────────"
    _check_port $MLX_PORT    && echo "  mlx_lm.server :$MLX_PORT   ✓" || echo "  mlx_lm.server :$MLX_PORT   ✗"
    _check_port $OLLAMA_PORT && echo "  ollama        :$OLLAMA_PORT ✓" || echo "  ollama        :$OLLAMA_PORT ✗"
    _check_port $COMFYUI_PORT && echo "  comfyui       :$COMFYUI_PORT ✓" || echo "  comfyui       :$COMFYUI_PORT ✗"
    echo "── Docker ────────────────────────────────────────"
    docker compose ps
}
cmd_logs() {
    local svc="${1:-}"
    if [ -n "$svc" ]; then docker compose logs -f "$svc"
    else docker compose logs -f & tail -f "$LOG_DIR/mlx.log" 2>/dev/null || true; fi
}
case "${1:-help}" in
    up)      cmd_up ;;
    down)    cmd_down ;;
    restart) cmd_restart ;;
    status)  cmd_status ;;
    logs)    cmd_logs "${2:-}" ;;
    pull)    _pull_mlx_models; _pull_ollama_models ;;
    setup)   cmd_setup ;;
    *)
        echo "Usage: ./launch.sh {setup|pull|up|down|restart|status|logs [svc]}"
        exit 1 ;;
esac
