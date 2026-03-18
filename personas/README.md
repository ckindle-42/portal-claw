# portal-claw Personas
JSON files mounted read-only into OpenWebUI at /app/backend/data/personas.
The persona_router Filter reads them at startup.
Personas inject system prompts only — they never change model selection.
Model selection is always manual.
Security workspace note: BaronLLM, WhiteRabbitNeo, and Lily are configured as
separate OpenWebUI model presets with tool calling DISABLED. The persona router
nudges users toward these presets for offensive security queries but cannot
enforce model choice.
