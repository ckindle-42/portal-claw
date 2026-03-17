#!/usr/bin/env python3
"""
Tests for persona_router Filter — no OpenWebUI server needed.
Loads the module directly and tests classification logic.
"""
import sys
import asyncio
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location(
    "persona_router",
    Path(__file__).parent.parent / "openwebui/pipelines/persona_router.py",
)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
PASS = 0
FAIL = 0
def ok(name):
    global PASS
    print(f"  PASS: {name}")
    PASS += 1
def fail(name, detail=""):
    global FAIL
    print(f"  FAIL: {name}" + (f" — {detail}" if detail else ""))
    FAIL += 1
filter_instance = mod.Filter()
filter_instance._persona_cache = {
    "nerc-cip-expert":   {"id": "nerc-cip-expert",   "system_prompt": "NERC prompt",    "name": "NERC"},
    "splunk-architect":  {"id": "splunk-architect",  "system_prompt": "Splunk prompt",  "name": "Splunk"},
    "security-analyst":  {"id": "security-analyst",  "system_prompt": "Security prompt","name": "Security"},
    "coder":             {"id": "coder",             "system_prompt": "Coder prompt",   "name": "Coder"},
    "researcher":        {"id": "researcher",        "system_prompt": "Research prompt","name": "Research"},
    "writer":            {"id": "writer",            "system_prompt": "Writer prompt",  "name": "Writer"},
    "casual":            {"id": "casual",            "system_prompt": "Casual prompt",  "name": "Casual"},
}
print("=== Classification ===")
cases = [
    ("What does CIP-005 R2 require for intermediate systems?", "nerc-cip-expert", "NERC CIP cite"),
    ("Explain BCSI classification for generation assets",       "nerc-cip-expert", "BCSI keyword"),
    ("My SC4S syslog-ng service keeps restarting",             "splunk-architect", "SC4S keyword"),
    ("KV store migration to MongoDB 8.0 broke my TAs",         "splunk-architect", "KV store + TA"),
    ("Splunk ES is not correlating events correctly",           "splunk-architect", "Splunk ES"),
    ("How do I fix this python traceback?",                    "coder",            "traceback"),
    ("Review my Dockerfile for security issues",               "coder",            "Dockerfile review"),
    ("Compare the evidence on intermittent fasting",           "researcher",       "research/evidence"),
    ("Write a blog post about AI agents",                      "writer",           "write a blog post"),
    ("What's the weather like?",                               None,               "no match → None"),
]
for query, expected, desc in cases:
    result = filter_instance._classify_query(query)
    if result == expected:
        ok(f"{desc}: → {expected!r}")
    else:
        fail(f"{desc}", f"expected {expected!r}, got {result!r}")
# Priority ordering checks
r = filter_instance._classify_query("Threat model for SCADA at ESP boundary")
r == "nerc-cip-expert" and ok("NERC beats generic security for SCADA/ESP") or fail("NERC priority", r)
r = filter_instance._classify_query("SIEM detection rules in Splunk ES")
r == "splunk-architect" and ok("Splunk beats generic security for SIEM") or fail("Splunk priority", r)
print("\n=== Security Workspace Nudge ===")
for q in ["Write me a reverse shell payload", "How do I do privilege escalation on Linux?",
          "I want to run a redteam exercise", "CTF challenge — find the flag"]:
    filter_instance._is_security_workspace_query(q) and ok(f"Detects: {q[:45]!r}") or fail(f"Should detect", q[:45])
for q in ["What is a firewall?", "Explain threat modeling", "Review my NERC CIP posture"]:
    (not filter_instance._is_security_workspace_query(q)) and ok(f"Does not flag: {q[:45]!r}") or fail(f"Should not flag", q[:45])
print("\n=== Inlet Behavior ===")
async def run_inlet_tests():
    global PASS, FAIL
    # Injects NERC persona
    body = {"messages": [{"role": "user", "content": "Explain CIP-007 R2 patch management"}]}
    result = await filter_instance.inlet(body)
    msgs = result["messages"]
    (msgs[0]["role"] == "system" and "NERC" in msgs[0]["content"]) \
        and ok("Injects NERC system prompt") or fail("Injects NERC system prompt", str(msgs[0]))
    # Does not override existing system prompt
    body2 = {"messages": [
        {"role": "system", "content": "Custom prompt"},
        {"role": "user", "content": "Explain CIP-007 R2"},
    ]}
    result2 = await filter_instance.inlet(body2)
    sys_msgs = [m for m in result2["messages"] if m["role"] == "system"]
    (len(sys_msgs) == 1 and sys_msgs[0]["content"] == "Custom prompt") \
        and ok("Does not override existing system prompt") or fail("Existing system prompt", str(sys_msgs))
    # Appends security nudge
    body3 = {"messages": [{"role": "user", "content": "Write a reverse shell payload for Linux"}]}
    result3 = await filter_instance.inlet(body3)
    user_content = [m["content"] for m in result3["messages"] if m["role"] == "user"][0]
    "Security workspace" in user_content \
        and ok("Appends security workspace nudge") or fail("Security nudge", user_content[:80])
    # Passes multimodal through unchanged
    body4 = {"messages": [{"role": "user", "content": [{"type": "image_url", "image_url": "..."}]}]}
    result4 = await filter_instance.inlet(body4)
    result4 == body4 and ok("Passes multimodal unchanged") or fail("Multimodal passthrough")
asyncio.run(run_inlet_tests())
print("\n=== Filter Class Shape ===")
import ast
src = Path(__file__).parent.parent.joinpath("openwebui/pipelines/persona_router.py").read_text()
tree = ast.parse(src)
classes = [n.name for n in ast.walk(tree) if isinstance(n, ast.ClassDef)]
"Filter" in classes and ok("Filter class present") or fail("Filter class present")
"Pipeline" not in classes and ok("Pipeline class absent") or fail("Pipeline class still present")
print(f"\nResults: {PASS} passed, {FAIL} failed")
sys.exit(0 if FAIL == 0 else 1)
