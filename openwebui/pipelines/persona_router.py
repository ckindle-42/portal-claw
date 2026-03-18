"""
persona_router.py — OpenWebUI Filter for query classification and persona injection.
REGISTRATION: Admin > Functions > Add Function, type = Filter.
This filter:
  1. Classifies incoming user message by keyword
  2. Injects matching persona system prompt (only if no system prompt already set)
  3. Nudges toward security workspace presets for offensive security queries
  4. Never changes model selection — always the user's decision
"""
from typing import Optional
from pydantic import BaseModel
import json
import logging
from pathlib import Path
logger = logging.getLogger("persona_router")
class Filter:
    class Valves(BaseModel):
        personas_dir: str = "/app/backend/data/personas"
        enable_classification: bool = True
        debug_classification: bool = False
    def __init__(self):
        self.name = "Persona Router"
        self.valves = self.Valves()
        self._persona_cache: dict = {}
    async def on_startup(self):
        self._load_personas()
    def _load_personas(self):
        personas_path = Path(self.valves.personas_dir)
        if not personas_path.exists():
            logger.warning(f"Personas directory not found: {personas_path}")
            return
        loaded = 0
        for f in personas_path.glob("*.json"):
            try:
                data = json.loads(f.read_text())
                if "id" in data and "system_prompt" in data:
                    self._persona_cache[data["id"]] = data
                    loaded += 1
            except Exception as e:
                logger.warning(f"Failed to load {f.name}: {e}")
        logger.info(f"Loaded {loaded} personas from {personas_path}")
    def _classify_query(self, message: str) -> Optional[str]:
        """Keyword classifier. First match wins. Specific rules before general ones."""
        msg = message.lower()
        rules = [
            # OT/NERC — before generic security
            (["nerc", "cip-", "cip 0", "bcsi", " bcs ", "ferc", "serc", "visa audit",
              "ot security", "ics security", "scada", "esp boundary", "eacms", "pacs",
              "intermediate system", "bulk electric"], "nerc-cip-expert"),
            # Splunk — before generic security
            (["splunk", "heavy forwarder", "kv store", "search head", "index cluster",
              "ta compatibility", "sc4s", "syslog-ng", "splunk es", "escu",
              "splunkd", "metrics.log"], "splunk-architect"),
            # Generic security
            (["threat model", "vulnerability assessment", "cve-", "cvss", "incident response",
              "security architecture", "zero trust", "penetration test", "risk assessment"],
             "security-analyst"),
            # Coding
            (["debug", "error:", "exception", "traceback", "function", "class ", "algorithm",
              "refactor", "code review", "dockerfile", "docker-compose", "bash script",
              "python script", "yaml", "json schema", "api endpoint", "regex"], "coder"),
            # Research
            (["research", "analyze", "compare ", "literature review", "evidence",
              "findings", "what does the research", "survey of"], "researcher"),
            # Writing
            (["write a ", "draft a", "edit this", "proofread", "story", "fiction",
              "narrative", "essay", "blog post", "cover letter"], "writer"),
        ]
        for keywords, persona_id in rules:
            if any(kw in msg for kw in keywords):
                if persona_id in self._persona_cache:
                    return persona_id
        return None
    def _is_security_workspace_query(self, message: str) -> bool:
        """Detect offensive queries that need Ollama-only security workspace models."""
        sec_keywords = [
            "redteam", "red team", "pentest", "penetration test payload",
            "exploit development", "offensive security", "reverse shell",
            "privilege escalation", "ctf ", "capture the flag",
            "whiterabbitneo", "baronllm", "lily cybersecurity",
        ]
        return any(kw in message.lower() for kw in sec_keywords)
    async def inlet(self, body: dict, user: Optional[dict] = None) -> dict:
        if not self.valves.enable_classification:
            return body
        messages = body.get("messages", [])
        if not messages:
            return body
        user_messages = [m for m in messages if m.get("role") == "user"]
        if not user_messages:
            return body
        last_user_msg = user_messages[-1].get("content", "")
        if not isinstance(last_user_msg, str):
            return body  # multimodal — skip
        # Security workspace nudge (advisory, not enforced — cannot control model choice)
        if self._is_security_workspace_query(last_user_msg):
            nudge = (
                "\n\n> ⚠️ **Security workspace query detected.** "
                "For BaronLLM / WhiteRabbitNeo / Lily-Cybersecurity, "
                "switch to the Security workspace preset and disable general MCP tools."
            )
            user_messages[-1]["content"] = last_user_msg + nudge
            body["messages"] = messages
        # Only inject persona if no system prompt already set — respect user overrides
        if any(m.get("role") == "system" for m in messages):
            return body
        persona_id = self._classify_query(last_user_msg)
        if not persona_id:
            return body
        persona = self._persona_cache[persona_id]
        system_prompt = persona.get("system_prompt", "")
        if not system_prompt:
            return body
        if self.valves.debug_classification:
            system_prompt = f"[PERSONA ROUTER: matched '{persona['name']}']\n\n{system_prompt}"
        body["messages"] = [{"role": "system", "content": system_prompt}] + messages
        return body
