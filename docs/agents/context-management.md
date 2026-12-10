# Context Management

## Budget
- Track input token usage
- Reduce context before work, never the work itself
- Four efficiency layers: RTK (tool output) → Caveman (replies) → Ponytail (code) → Context management (input reduction)

## Checkpoints
- `scripts/checkpoint.sh` writes `docs/automation/state.md` at handoff boundaries
- Compaction at boundaries between sessions
- Restore from checkpoint on resume

## Unresolved Work
- Track errors, blockers, next actions
- Preserve across sessions via checkpoint