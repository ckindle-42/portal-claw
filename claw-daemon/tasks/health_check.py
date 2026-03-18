import os
import logging
import httpx
logger = logging.getLogger("claw-daemon.health_check")
# These are injected by docker-compose (see claw-daemon service environment block).
OPENWEBUI_URL = os.environ["OPENWEBUI_URL"]
QDRANT_URL = os.environ["QDRANT_URL"]
MCPO_URL = os.environ["MCPO_URL"]
MCPO_API_KEY = os.environ.get("MCPO_API_KEY", "")
async def run_health_check():
    checks = {
        "openwebui": (f"{OPENWEBUI_URL}/health", {}),
        "qdrant":    (f"{QDRANT_URL}/readyz", {}),
        "mcpo":      (f"{MCPO_URL}/docs", {"Authorization": f"Bearer {MCPO_API_KEY}"}),
    }
    results = {}
    async with httpx.AsyncClient(timeout=10.0) as client:
        for name, (url, headers) in checks.items():
            try:
                r = await client.get(url, headers=headers)
                results[name] = "ok" if r.status_code < 400 else f"degraded ({r.status_code})"
            except Exception as e:
                results[name] = f"unreachable ({type(e).__name__})"
    degraded = {k: v for k, v in results.items() if v != "ok"}
    if degraded:
        logger.warning(f"Degraded services: {degraded}")
    else:
        logger.debug(f"All services healthy: {list(results)}")
    return results
