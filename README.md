# portal-claw
Self-hosted local AI stack for M4 Pro Mac. OpenWebUI as daily-driver chat/RAG
interface with MCP tool calling, proactive agent daemon, and persistent memory.
Inspired by OpenClaw's architecture — without OpenClaw's attack surface.
## Quick start
```bash
git clone https://github.com/ckindle-42/portal-claw.git && cd portal-claw
./launch.sh setup
nano .env.secrets          # set WEBUI_SECRET_KEY, MCPO_API_KEY, OPENWEBUI_API_KEY, BRAVE_API_KEY
./launch.sh pull
./launch.sh up
```
Open http://localhost:3000
## First-run steps
1. Create admin account (signup disabled after first user)
2. Admin > Functions > Add Function → upload `openwebui/pipelines/persona_router.py`, type: **Filter**
3. Admin > Tool Servers → verify MCPO at `http://host.docker.internal:8000`
4. Settings > Connections → verify MLX (:8081) and Ollama (:11434)
## Commands
```
./launch.sh setup      dep check + .env creation
./launch.sh pull       download all models (reads models.yaml)
./launch.sh up         start everything
./launch.sh down       stop everything cleanly
./launch.sh restart    down then up
./launch.sh status     show service health
./launch.sh logs [svc] tail logs
```
## Tests
```bash
chmod +x tests/*.sh
./tests/test_stack_health.sh
./tests/test_mcp_tools.sh
./tests/test_claw_daemon.sh
python3 tests/test_persona_routing.py
./tests/test_model_selection.sh
```
## Ports
| Port  | Service       |
|-------|---------------|
| 3000  | OpenWebUI     |
| 8000  | MCPO (auth required) |
| 6333  | Qdrant        |
| 8081  | mlx_lm.server |
| 8888  | claw-daemon   |
| 11434 | Ollama        |
| 8188  | ComfyUI (optional) |
