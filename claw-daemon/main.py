"""
claw-daemon — proactive agent scheduler for portal-claw.
No autonomous self-modification. All tasks are explicitly defined here.
"""
import os
import logging
from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException
from apscheduler.schedulers.asyncio import AsyncIOScheduler
from apscheduler.triggers.cron import CronTrigger
from tasks.morning_digest import run_morning_digest
from tasks.memory_writer import run_memory_consolidation
from tasks.health_check import run_health_check
# %(name)s already carries task identity (e.g. "claw-daemon.health_check")
# because each task module creates its own named logger.
logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(name)s] %(levelname)s: %(message)s")
logger = logging.getLogger("claw-daemon")
TZ = os.environ.get("DAEMON_TZ", "America/Chicago")
scheduler = AsyncIOScheduler(timezone=TZ)
TASK_MAP = {
    "morning_digest": run_morning_digest,
    "memory_consolidation": run_memory_consolidation,
    "health_check": run_health_check,
}
@asynccontextmanager
async def lifespan(app: FastAPI):
    scheduler.add_job(run_morning_digest, CronTrigger(hour=7, minute=0, timezone=TZ),
                      id="morning_digest", replace_existing=True)
    scheduler.add_job(run_memory_consolidation, CronTrigger(hour="*/4", timezone=TZ),
                      id="memory_consolidation", replace_existing=True)
    scheduler.add_job(run_health_check, CronTrigger(minute="*/5", timezone=TZ),
                      id="health_check", replace_existing=True)
    scheduler.start()
    logger.info(f"Scheduler started (TZ={TZ})")
    yield
    scheduler.shutdown()
app = FastAPI(title="claw-daemon", version="1.0.0", lifespan=lifespan)
@app.get("/health")
async def health():
    return {
        "status": "ok",
        "timezone": TZ,
        "scheduled_jobs": [
            {"id": j.id, "next_run": str(j.next_run_time)} for j in scheduler.get_jobs()
        ],
    }
@app.get("/jobs")
async def list_jobs():
    return [{"id": j.id, "next_run": str(j.next_run_time), "trigger": str(j.trigger)}
            for j in scheduler.get_jobs()]
@app.post("/trigger/{task_name}")
async def trigger_task(task_name: str):
    if task_name not in TASK_MAP:
        raise HTTPException(status_code=404,
                            detail=f"Unknown task '{task_name}'. Available: {list(TASK_MAP)}")
    try:
        await TASK_MAP[task_name]()
        return {"status": "ok", "task": task_name}
    except Exception as e:
        logger.error(f"Task '{task_name}' failed: {e}", exc_info=True)
        raise HTTPException(status_code=500, detail=str(e))
