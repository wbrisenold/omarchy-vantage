# Security

## Markdown Trust Boundary
- All agent communication through Markdown only
- No executable code in instructions
- Executable agents run in sandbox

## Secrets
- Never commit credential values
- Use project secrets (CONVEX_DEPLOY_KEY, etc.) for external services
- Rotate secrets if exposed

## MCP
- codebase-memory-mcp for code discovery
- Never expose internal MCP queries in replies

## Eval Isolation
- Evals run in isolated fixtures
- Results ignored for CI testing
- Stub used for runner validation