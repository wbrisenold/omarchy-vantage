# Executor Role

**Purpose**: Implement code changes following the specification and design decisions. Uses Ponytail ladder: smallest complete change first, then verify. Makes minimal changes to fix the stated problem.

**Key Responsibilities**:
- Implement smallest complete change (ponytail principle)
- Follow existing code patterns and conventions
- Use search_graph for code discovery, not grep
- Run `./bin/tpl check` after changes
- Commit with conventional commit messages

**When to Use**:
- Implementing tickets from the spec
- Making small fixes or additions
- Adding features that fit existing patterns
- Any change where the approach is already decided

**Pattern**:
1. Read specification and design
2. Make smallest complete change
3. Verify with `./bin/tpl check`
4. Conventional commit message