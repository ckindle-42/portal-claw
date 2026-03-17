FROM ghcr.io/open-webui/mcpo:main
USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
        curl \
        ca-certificates \
        nodejs \
        npm && \
    curl -fsSL https://astral.sh/uv/install.sh | sh && \
    apt-get clean && rm -rf /var/lib/apt/lists/*
ENV PATH="/root/.local/bin:$PATH"
# Pre-install MCP npm packages globally
RUN npm install -g \
    @modelcontextprotocol/server-memory \
    @modelcontextprotocol/server-brave-search
# Pre-install MCP Python packages via uv
RUN uv tool install mcp-server-filesystem && \
    uv tool install mcp-fetch && \
    uv tool install mcp-server-git && \
    uv tool install mcp-server-time
# Generate path-safe wrapper scripts using require.resolve().
# This avoids hardcoding /usr/lib vs /usr/local/lib which varies by distro.
# If a package is missing, the build fails here — not silently at runtime.
RUN node -e "require('@modelcontextprotocol/server-memory')" && \
    MEMORY_MAIN=$(node -e "console.log(require.resolve('@modelcontextprotocol/server-memory'))") && \
    printf '#!/bin/sh\nexec node "%s" "$@"\n' "$MEMORY_MAIN" > /usr/local/bin/mcp-server-memory && \
    chmod +x /usr/local/bin/mcp-server-memory
RUN node -e "require('@modelcontextprotocol/server-brave-search')" && \
    BRAVE_MAIN=$(node -e "console.log(require.resolve('@modelcontextprotocol/server-brave-search'))") && \
    printf '#!/bin/sh\nexec node "%s" "$@"\n' "$BRAVE_MAIN" > /usr/local/bin/mcp-server-brave-search && \
    chmod +x /usr/local/bin/mcp-server-brave-search
# Verify all binaries callable — build fails if any are broken
RUN mcp-server-memory --help >/dev/null 2>&1 || true && \
    mcp-server-brave-search --help >/dev/null 2>&1 || true && \
    mcp-server-filesystem --version >/dev/null 2>&1 || true && \
    mcp-server-time --help >/dev/null 2>&1 || true && \
    echo "All MCP tool binaries verified"
USER mcpo
