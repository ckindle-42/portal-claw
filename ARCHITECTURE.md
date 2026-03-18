# portal-claw Architecture
## Stack
```
M4 Pro Mac Mini — 64GB unified memory, macOS 15+
NATIVE macOS (Metal GPU, no Docker overhead)
  mlx_lm.server  :8081   Primary inference (MLX models, HuggingFace)
  ollama         :11434  Fallback + security workspace models
  comfyui        :8188   Image generation (optional)
DOCKER COMPOSE
  openwebui      :3000   Chat/RAG primary interface (sole user-facing UI)
  mcpo           :8000   MCP → OpenAPI proxy (pre-installed tools, offline-safe)
  qdrant         :6333   Vector store (RAG + future unified memory)
  claw-daemon    :8888   Proactive scheduler (morning digest, health checks)
  python-sandbox :9000   Sandboxed code execution (internal network only)
```
## Docker Network Topology
```
default network (bridge, external routing enabled)
  openwebui, mcpo, qdrant, claw-daemon
internal network (bridge, internal: true — NO default gateway)
  mcpo, python-sandbox
mcpo straddles both networks:
  - default → internet access for fetch + brave-search tools
  - internal → can reach python-sandbox by hostname
python-sandbox is on internal ONLY:
  - mcpo can call http://python-sandbox:9000 via shared internal subnet
  - sandbox has no gateway → outbound internet connections physically impossible
```

### Network Diagram
```
  ┌─── HOST (macOS) ───────────────────────────────────────────────────────┐
  │  mlx_lm.server :8081    ollama :11434    comfyui :8188                 │
  └───────────────────────────────┬────────────────────────────────────────┘
                                  │ host.docker.internal
  ┌─── DOCKER: default network ───┴──────────────────────────────────────┐
  │  ┌──────────────┐  ┌──────────┐  ┌─────────┐  ┌──────────────────┐  │
  │  │  openwebui   │  │   mcpo   │  │  qdrant │  │   claw-daemon    │  │
  │  │   :3000      │  │  :8000   │  │  :6333  │  │    :8888         │  │
  │  └──────────────┘  └────┬─────┘  └─────────┘  └──────────────────┘  │
  │                          │                                             │
  │  ┌─── DOCKER: internal network (internal: true, NO gateway) ─────┐   │
  │  │                  │                                             │   │
  │  │          ┌───────┴──────┐                                      │   │
  │  │          │ python-sandbox│  ← mcpo only, no internet egress    │   │
  │  │          │    :9000      │                                      │   │
  │  │          └──────────────┘                                      │   │
  │  └────────────────────────────────────────────────────────────────┘   │
  └──────────────────────────────────────────────────────────────────────┘
        │                                             │
   :3000 (user)                               :6333/:8000/:8888 (internal)
```

Attaching python-sandbox to the default network (even alongside internal) would give it
a default gateway and full internet access — Docker does not firewall across interfaces.
The only correct topology is: sandbox internal-only, MCPO straddles.
## Model routing
Manual always. User picks model. Personas inject system prompts only.
MLX: Qwen3-Coder (8GB), Qwen3.5-35B (22GB), Devstral (14GB) — Metal-accelerated
Ollama: llama3.2:3b (daemon tasks), qwen2.5:14b (general)
Security (Ollama-only): BaronLLM, WhiteRabbitNeo, Lily-Cybersecurity
## Memory (Phase 1)
Two stores, not yet unified:
- memory MCP tool → /app/data/memory.json (structured knowledge graph)
- Qdrant → OpenWebUI RAG (document embeddings)
Phase 2: claw-daemon embeds memory.json into Qdrant → single retrieval path.
## OpenClaw patterns adopted
| Feature | Implementation |
|---------|----------------|
| Skill/SKILL.md | SKILL.md per MCP server + persona JSON files |
| Proactive cron | claw-daemon APScheduler (explicit task list) |
| Persistent memory | Qdrant + mcp-server-memory |
| Per-tool scoping | MCPO + Docker network isolation |
| Security sandbox | python-sandbox: read_only, internal-only, multiprocessing |
## OpenClaw features excluded
| Feature | Reason |
|---------|--------|
| WhatsApp/Telegram gateway | Wrong interface — OpenWebUI IS the interface |
| Autonomous skill writing | CVE-2026-25253 vulnerability class |
| ClawHub pull-on-demand | Replaced by pre-installed, version-pinned tools |
