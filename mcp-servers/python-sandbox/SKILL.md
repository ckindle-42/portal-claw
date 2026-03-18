# python-sandbox SKILL.md
Phase 1: Documentation only.
## Capability
Sandboxed Python 3.12. 30s hard timeout. No network egress (internal Docker network only).
Fresh subprocess per request — no state leaks between calls.
## Available libraries
numpy, pandas, matplotlib, scipy
## Use for
- Data analysis and transformation
- Math/statistics calculations
- Generating charts (matplotlib)
- String processing
## Do NOT use for
- Network requests (no egress — will fail)
- Installing packages (fixed at build time)
- Persistent state between calls (fresh process each time — by design)
- Operations over 30 seconds
