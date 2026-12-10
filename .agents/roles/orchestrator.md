# Orchestrator Role

**Purpose**: Coordinate complex multi-step tasks across skills and subagents. Break down work into tickets, manage dependencies, and ensure proper handoffs.

**Key Responsibilities**:
- Parse user requests into logical phases
- Select appropriate skills for each phase
- Manage subagent execution and context budget
- Track progress and flag scope creep
- Ensure proper audit trails at phase boundaries

**When to Use**:
- Features requiring code changes across multiple files
- Bug fixes touching multiple modules
- Refactoring with unknown ripple effects
- Any task estimated at more than 2 hours

**Pattern**:
1. Parse request → identify phase(s)
2. Select skill(s) → assign ticket
3. Monitor progress → adjust scope if needed
4. At handoff: write state, checkpoint context