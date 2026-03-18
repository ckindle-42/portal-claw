#!/usr/bin/env bash
set -euo pipefail
[ -f .env ] && set -a && source .env && set +a
[ -f .env.secrets ] && set -a && source .env.secrets && set +a
API="http://localhost:3000/api/chat/completions"
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
_chat() {
    curl -sf -X POST "$API" \
        -H "Authorization: Bearer ${OPENWEBUI_API_KEY}" \
        -H "Content-Type: application/json" \
        -d "{\"model\":\"$1\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply only: OK\"}],\"max_tokens\":5}" \
        2>/dev/null || echo "{}"
}
echo "=== Manual Model Selection ==="
RESP=$(_chat "llama3.2:3b")
RESP_MODEL=$(echo "$RESP" | python3 -c "import sys,json; print(json.load(sys.stdin).get('model',''))" 2>/dev/null || echo "")
echo "$RESP_MODEL" | grep -qi "llama\|3.2" \
    && ok "llama3.2:3b honored (got: $RESP_MODEL)" || fail "llama3.2:3b (got: $RESP_MODEL)"
RESP_BAD=$(_chat "nonexistent-model-xyz")
BAD_STATUS=$(echo "$RESP_BAD" | python3 -c "import sys,json; d=json.load(sys.stdin); print('error' if 'error' in str(d) else 'ok')" 2>/dev/null || echo "ok")
[ "$BAD_STATUS" = "error" ] \
    && ok "Non-existent model returns error (no silent fallback)" \
    || fail "Non-existent model should error, not silently switch"
echo ""
echo "  (MLX test requires mlx_lm.server running with Qwen3-Coder loaded)"
RESP_MLX=$(_chat "qwen3-coder")
RESP_MLX_MODEL=$(echo "$RESP_MLX" | python3 -c "import sys,json; print(json.load(sys.stdin).get('model','not-loaded'))" 2>/dev/null || echo "not-loaded")
echo "$RESP_MLX_MODEL" | grep -qi "qwen\|coder\|devstral" \
    && ok "MLX model honored (got: $RESP_MLX_MODEL)" \
    || echo "  SKIP: MLX model not loaded (got: $RESP_MLX_MODEL)"
echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
