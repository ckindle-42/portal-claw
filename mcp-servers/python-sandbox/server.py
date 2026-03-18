"""
python-sandbox — sandboxed Python execution exposed as OpenAPI.
Consumed by MCPO as type: openapi.
Each execution runs in a fresh multiprocessing worker — prevents module-level
state, background threads, and globals from persisting between requests.
"""
import ast
import io
import os
import contextlib
import traceback
import multiprocessing
from typing import Optional
from fastapi import FastAPI
from pydantic import BaseModel
app = FastAPI(
    title="python-sandbox",
    description="Sandboxed Python 3.12. 30s timeout, no network, multiprocessing isolation per request.",
    version="1.0.0",
)
MAX_EXEC_SECONDS = int(os.environ.get("SANDBOX_MAX_EXEC_SECONDS", "30"))
MAX_OUTPUT_BYTES = int(os.environ.get("SANDBOX_MAX_OUTPUT_BYTES", "65536"))
class ExecuteRequest(BaseModel):
    code: str
    description: Optional[str] = None
class ExecuteResponse(BaseModel):
    output: str
    error: Optional[str] = None
    truncated: bool = False
def _worker(code: str, result_queue: multiprocessing.Queue) -> None:
    """
    Runs in a fresh subprocess per request.
    All state (imports, globals, threads) dies when this process exits.
    """
    stdout_buf = io.StringIO()
    stderr_buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
            exec_globals: dict = {"__builtins__": __builtins__, "__name__": "__main__"}
            exec(code, exec_globals)
        result_queue.put({
            "output": stdout_buf.getvalue(),
            "error": stderr_buf.getvalue() or None,
            "truncated": False,
        })
    except Exception:
        result_queue.put({
            "output": stdout_buf.getvalue(),
            "error": traceback.format_exc(),
            "truncated": False,
        })
def _safe_execute(code: str) -> ExecuteResponse:
    try:
        ast.parse(code)
    except SyntaxError as e:
        return ExecuteResponse(output="", error=f"SyntaxError: {e}")
    result_queue: multiprocessing.Queue = multiprocessing.Queue()
    proc = multiprocessing.Process(target=_worker, args=(code, result_queue), daemon=True)
    proc.start()
    proc.join(timeout=MAX_EXEC_SECONDS)
    if proc.is_alive():
        proc.terminate()
        proc.join(timeout=2)
        proc.kill()
        return ExecuteResponse(
            output="",
            error=f"Execution terminated: exceeded {MAX_EXEC_SECONDS}s timeout",
        )
    if result_queue.empty():
        return ExecuteResponse(output="", error="Execution produced no result (worker crashed)")
    result = result_queue.get_nowait()
    output = result.get("output", "")
    error = result.get("error")
    truncated = False
    if len(output.encode()) > MAX_OUTPUT_BYTES:
        output = output.encode()[:MAX_OUTPUT_BYTES].decode(errors="replace") + "\n[OUTPUT TRUNCATED]"
        truncated = True
    return ExecuteResponse(output=output, error=error, truncated=truncated)
@app.get("/health")
def health():
    return {
        "status": "ok",
        "limits": {"max_exec_seconds": MAX_EXEC_SECONDS, "max_output_bytes": MAX_OUTPUT_BYTES},
        "isolation": "multiprocessing per-request",
    }
@app.post("/execute", response_model=ExecuteResponse)
def execute(req: ExecuteRequest):
    return _safe_execute(req.code)
