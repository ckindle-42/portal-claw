# portal-claw MCP Tool Catalog
Phase 1: Documentation-only. Not read at runtime.
Phase 2: claw-daemon will read SKILL.md files and populate `description` fields
in config.json, surfacing guidance to the LLM via the OpenAPI spec OpenWebUI reads.
## Available Tools
| Tool | Scope | Best for |
|------|-------|----------|
| filesystem | /workspace (rw), /documents (ro) | Reading/writing local files |
| memory | Persistent JSON knowledge graph | Storing facts across sessions |
| fetch | Any URL, robots.txt respected, 50KB cap | Reading web pages, docs |
| brave-search | Brave Search API | Web search, current events |
| git | /workspace repo only | Commits, diffs, history |
| time | No external calls | Datetime, timezone math |
| python | Sandboxed, no network | Data analysis, calculations |
## Memory Strategy (Phase 1)
Two separate stores — not yet unified:
- `memory` tool → /app/data/memory.json (structured knowledge graph)
  - Retrieval: call memory tool directly in any session
- Qdrant → OpenWebUI RAG (document embeddings)
  - Retrieval: OpenWebUI RAG pipeline on uploaded documents
Phase 2: claw-daemon memory_consolidation embeds memory.json entries into Qdrant,
creating a single retrieval path via OpenWebUI RAG.
## Security
- Tools enabled per-model-preset in OpenWebUI — not all tools on all models
- Security workspace presets (baron/whiterabbit/lily): tool calling DISABLED
- python-sandbox: internal-only Docker network (no egress), read_only, resource caps
- filesystem: strictly scoped — nothing outside /workspace and /documents
