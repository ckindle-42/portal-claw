#!/usr/bin/env bash
set -euo pipefail
[ -f .env ] && set -a && source .env && set +a
[ -f .env.secrets ] && set -a && source .env.secrets && set +a
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
echo "=== Stack Health ==="
curl -sf "http://localhost:3000/health" >/dev/null 2>&1        && ok "OpenWebUI :3000"     || fail "OpenWebUI :3000"
curl -sf -H "Authorization: Bearer ${MCPO_API_KEY}" \
    "http://localhost:8000/docs" >/dev/null 2>&1                && ok "MCPO :8000 (auth)"  || fail "MCPO :8000 (auth)"
curl -sf "http://localhost:6333/readyz" >/dev/null 2>&1        && ok "Qdrant :6333"        || fail "Qdrant :6333"
curl -sf "http://localhost:8888/health" >/dev/null 2>&1        && ok "claw-daemon :8888"   || fail "claw-daemon :8888"
curl -sf "http://localhost:8081/v1/models" >/dev/null 2>&1     && ok "MLX :8081"           || fail "MLX :8081"
lsof -ti tcp:11434 >/dev/null 2>&1                             && ok "Ollama :11434"       || fail "Ollama :11434"
echo ""
echo "=== Python Sandbox Reachability ==="
PY_SCHEMA=$(curl -sf -H "Authorization: Bearer ${MCPO_API_KEY}" \
    "http://localhost:8000/python/openapi.json" 2>/dev/null || echo "{}")
echo "$PY_SCHEMA" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert 'execute' in str(d) or 'paths' in d, f'Unexpected schema: {d}'
" && ok "MCPO → python-sandbox reachable" || fail "MCPO → python-sandbox (check network topology)"
echo ""
echo "=== Config Validation ==="
python3 - << 'PYEOF'
import yaml, sys
with open("models.yaml") as f:
    d = yaml.safe_load(f)
assert "mlx" in d and "ollama" in d
mlx = d["mlx"]
max_gb = mlx["max_size_gb"]
models = mlx.get("models", [])
# Size-gate check: fails loudly if any model exceeds the configured limit
violations = [
    f"{m['id']} ({m.get('size_gb', '?')}GB > {max_gb}GB limit)"
    for m in models
    if m.get("size_gb", 0) > max_gb
]
if violations:
    print("  FAIL: models.yaml size-gate violations:")
    for v in violations:
        print(f"    - {v}")
    sys.exit(1)
print(f"  PASS: models.yaml valid — {len(models)} MLX models, all <= {max_gb}GB")
print(f"  PASS: {len(d['ollama']['models'])} Ollama models defined")
# Regression guard — MiniMax must stay excluded
mlx_ids = [m["id"] for m in models]
assert not any("MiniMax" in mid or "minimax" in mid.lower() for mid in mlx_ids), \
    "MiniMax-M2-4bit must not be in MLX models (129GB exceeds limit)"
print("  PASS: MiniMax-M2-4bit correctly excluded")
PYEOF
echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
