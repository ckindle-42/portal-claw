import os
import logging
from datetime import datetime
import httpx
logger = logging.getLogger("claw-daemon.morning_digest")
OPENWEBUI_URL = os.environ["OPENWEBUI_URL"]
OPENWEBUI_API_KEY = os.environ["OPENWEBUI_API_KEY"]
# Explicit model required — "default" is not a valid OpenWebUI model identifier
DAEMON_DEFAULT_MODEL = os.environ.get("DAEMON_DEFAULT_MODEL", "llama3.2:3b")
async def run_morning_digest():
    today = datetime.now().strftime("%Y-%m-%d %A")
    logger.info(f"Running morning digest for {today}")
    try:
        async with httpx.AsyncClient(timeout=120.0) as client:
            response = await client.post(
                f"{OPENWEBUI_URL}/api/chat/completions",
                headers={"Authorization": f"Bearer {OPENWEBUI_API_KEY}",
                         "Content-Type": "application/json"},
                json={
                    "model": DAEMON_DEFAULT_MODEL,
                    "messages": [
                        {"role": "system", "content": (
                            "You are a concise daily briefing assistant. "
                            "Generate a short morning digest: 3-5 bullets covering "
                            "what day it is, any pending context to carry forward, "
                            "and a one-line focus suggestion. Be specific, not generic."
                        )},
                        {"role": "user", "content": f"Good morning. Today is {today}. Generate my morning briefing."},
                    ],
                    "max_tokens": 400,
                },
            )
            response.raise_for_status()
            digest = response.json()["choices"][0]["message"]["content"]
            logger.info(f"Morning digest ({len(digest)} chars):\n{digest}")
            # TODO Phase 2: write digest to Qdrant collection "daily_digests"
    except httpx.HTTPStatusError as e:
        logger.error(f"Morning digest HTTP error {e.response.status_code}: {e}", exc_info=True)
        raise
    except httpx.RequestError as e:
        logger.error(f"Morning digest connection error ({type(e).__name__}): {e}", exc_info=True)
        raise
    except Exception as e:
        logger.error(f"Morning digest unexpected error: {e}", exc_info=True)
        raise
