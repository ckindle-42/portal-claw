#!/usr/bin/env bash
set -euo pipefail
DAEMON="http://localhost:8888"
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
echo "=== claw-daemon ==="
HEALTH=$(curl -sf "$DAEMON/health" 2>/dev/null || echo "{}")
echo "$HEALTH" | python3 -c "import sys,json; d=json.load(sys.stdin); exit(0 if d.get('status')=='ok' else 1)" \
    && ok "health endpoint" || fail "health endpoint"
JOBS=$(curl -sf "$DAEMON/jobs" 2>/dev/null || echo "[]")
for job in morning_digest memory_consolidation health_check; do
    echo "$JOBS" | grep -q "$job" && ok "job '$job' scheduled" || fail "job '$job' not found"
done
TRIGGER=$(curl -sf -X POST "$DAEMON/trigger/health_check" 2>/dev/null || echo "{}")
echo "$TRIGGER" | python3 -c "import sys,json; d=json.load(sys.stdin); exit(0 if d.get('status')=='ok' else 1)" \
    && ok "manual trigger: health_check" || fail "manual trigger: health_check"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$DAEMON/trigger/nonexistent_task" 2>/dev/null)
[ "$HTTP_CODE" = "404" ] && ok "unknown task returns 404" || fail "unknown task returns 404 (got $HTTP_CODE)"
echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
