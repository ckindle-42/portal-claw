#!/usr/bin/env bash
set -euo pipefail
[ -f .env ] && set -a && source .env && set +a
[ -f .env.secrets ] && set -a && source .env.secrets && set +a
BASE="http://localhost:8000"
AUTH="Authorization: Bearer ${MCPO_API_KEY}"
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
echo "=== MCPO Tool Discovery ==="
for tool in filesystem memory fetch brave-search git time python; do
    curl -sf -H "$AUTH" "$BASE/$tool/openapi.json" >/dev/null 2>&1 \
        && ok "$tool schema" || fail "$tool schema"
done
echo ""
echo "=== MCPO Tool Execution ==="
TIME_R=$(curl -sf -X POST "$BASE/time/get_current_time" \
    -H "$AUTH" -H "Content-Type: application/json" \
    -d '{"timezone":"America/Chicago"}' 2>/dev/null || echo "{}")
echo "$TIME_R" | python3 -c "import sys,json; d=json.load(sys.stdin); exit(0 if 'timezone' in str(d) else 1)" \
    && ok "time tool" || fail "time tool"
FS_R=$(curl -sf -X POST "$BASE/filesystem/list_directory" \
    -H "$AUTH" -H "Content-Type: application/json" \
    -d '{"path":"/workspace"}' 2>/dev/null || echo "{}")
echo "$FS_R" | python3 -c "import sys,json; json.load(sys.stdin)" \
    && ok "filesystem /workspace" || fail "filesystem /workspace"
FS_ESC=$(curl -sf -X POST "$BASE/filesystem/list_directory" \
    -H "$AUTH" -H "Content-Type: application/json" \
    -d '{"path":"/etc"}' 2>/dev/null || echo "blocked")
echo "$FS_ESC" | grep -qi "error\|denied\|blocked\|outside\|allowed" \
    && ok "filesystem scope blocks /etc" || fail "filesystem scope blocks /etc"
PY_R=$(curl -sf -X POST "http://localhost:9000/execute" \
    -H "Content-Type: application/json" \
    -d '{"code":"print(2 + 2)"}' 2>/dev/null || echo "{}")
echo "$PY_R" | python3 -c "import sys,json; d=json.load(sys.stdin); assert '4' in d.get('output',''), f'Expected 4, got: {d}'" \
    && ok "python sandbox: 2+2=4" || fail "python sandbox: 2+2=4"
PY_STATE=$(curl -sf -X POST "http://localhost:9000/execute" \
    -H "Content-Type: application/json" \
    -d '{"code":"print(globals().get(\"__test_state__\", \"clean\"))"}' 2>/dev/null || echo "{}")
echo "$PY_STATE" | python3 -c "import sys,json; d=json.load(sys.stdin); assert 'clean' in d.get('output',''), f'State leaked: {d}'" \
    && ok "python sandbox: no state leakage" || fail "python sandbox: state leaked"
PY_TIMEOUT=$(curl -sf -X POST "http://localhost:9000/execute" \
    -H "Content-Type: application/json" \
    -d '{"code":"import time; time.sleep(60)"}' 2>/dev/null || echo "{}")
echo "$PY_TIMEOUT" | python3 -c "import sys,json; d=json.load(sys.stdin); e=d.get('error',''); assert 'timeout' in e.lower() or 'terminated' in e.lower(), f'Timeout not enforced: {d}'" \
    && ok "python sandbox: timeout enforced" || fail "python sandbox: timeout enforced"

# Memory exhaustion — allocating > worker limit should produce an error or be killed,
# not hang or silently succeed with full allocation.
PY_MEM=$(curl -sf --max-time 45 -X POST "http://localhost:9000/execute" \
    -H "Content-Type: application/json" \
    -d '{"code":"x = bytearray(300 * 1024 * 1024)"}' 2>/dev/null || echo "{}")
echo "$PY_MEM" | python3 -c "
import sys, json
d = json.load(sys.stdin)
err = (d.get('error') or '').lower()
out = (d.get('output') or '').lower()
# Accept: MemoryError, killed/terminated by OOM, or empty output with error
ok = ('memoryerror' in err or 'memory' in err or 'killed' in err or
      'terminated' in err or ('error' in err and d.get('output','') == ''))
assert ok, f'Memory limit not enforced: {d}'" \
    && ok "python sandbox: memory limit enforced" || fail "python sandbox: memory limit enforced"

# Output truncation — large stdout must be capped at MAX_OUTPUT_BYTES
PY_TRUNC=$(curl -sf --max-time 45 -X POST "http://localhost:9000/execute" \
    -H "Content-Type: application/json" \
    -d '{"code":"print(\"A\" * 200000)"}' 2>/dev/null || echo "{}")
echo "$PY_TRUNC" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert d.get('truncated') is True or 'TRUNCATED' in d.get('output',''), f'Output not truncated: truncated={d.get(\"truncated\")}, len={len(d.get(\"output\",\"\"))}'" \
    && ok "python sandbox: output truncated" || fail "python sandbox: output truncated"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
