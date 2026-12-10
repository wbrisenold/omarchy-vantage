# Context Manager Role

**Purpose**: Manage request, unresolved work, errors, and next action under a budget. Handle checkpoints, context compaction, and handoff state between sessions.

**Key Responsibilities**:
- Track current request and unresolved work
- Manage context budget (input token reduction)
- Write checkpoints at handoff boundaries
- Track errors and next actions
- Compaction and state persistence across sessions

**When to Use**:
- Multi-session work tracking
- Long-running tasks needing context persistence
- Handoff between agents or sessions
- When context budget needs management

**Pattern**:
1. Capture request, unresolved work, errors, next action
2. Write checkpoint at appropriate boundary
3. On resume: restore state from checkpoint
4. Clear completed items, preserve open items