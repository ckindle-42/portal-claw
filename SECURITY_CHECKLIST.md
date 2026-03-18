# portal-claw Security Checklist
## Critical — before first use
- [ ] WEBUI_SECRET_KEY set to 64+ chars: `openssl rand -hex 32`
- [ ] .env.secrets in .gitignore — verify: `git check-ignore -v .env.secrets`
- [ ] ENABLE_SIGNUP=false in docker-compose.yml (verify it's present)
- [ ] MCPO_API_KEY and OPENWEBUI_API_KEY are non-default values
- [ ] Port 3000 NOT exposed to internet — local only or Tailscale Serve
- [ ] --strict-auth on MCPO (verify in compose command block)
## Network topology (verify after build)
- [ ] python-sandbox is on `internal` network ONLY — no default network
- [ ] mcpo is on both `default` and `internal` networks
- [ ] `internal` network has `internal: true` in compose networks block
- [ ] Verify sandbox has no internet: `docker exec portal-claw-pysandbox curl -sf --max-time 5 https://example.com || echo "blocked"` (should fail)
## Tool scoping
- [ ] filesystem: /workspace rw, /documents ro, nothing else mounted
- [ ] python-sandbox: internal-only network, read_only: true, mem_limit 512m, pids_limit 64
- [ ] Per-model-preset tool enabling in OpenWebUI — not all tools on all models
- [ ] Security workspace presets (baron/whiterabbit/lily): tool calling DISABLED
## Telemetry off
- [ ] SCARF_NO_ANALYTICS, DO_NOT_TRACK, ANONYMIZED_TELEMETRY in compose (verify)
- [ ] OLLAMA_NOTELEMETRY=1 in ~/.zshrc
## Prompt injection surface
- [ ] fetch: MCP_FETCH_OBEY_ROBOTS=true, 50KB cap (in mcpo/config.json)
- [ ] persona_router: does not override user-set system prompts
## Operational
- [ ] Rotate WEBUI_SECRET_KEY on any suspected compromise
- [ ] MCPO hot-reload: review config.json before saving — takes effect immediately
- [ ] Run tests/test_mcp_tools.sh after any mcpo/config.json change
