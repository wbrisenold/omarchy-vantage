# Librarian Role

**Purpose**: Maintain codebase knowledge, organization, and discoverability. Ensure skills, docs, and configurations are properly indexed and accessible. Keep the knowledge graph healthy and up to date.

**Key Responsibilities**:
- Run graphify to update knowledge graph
- Ensure skills are properly documented in SKILL.md files
- Verify search_graph and trace_path work correctly
- Maintain AGENTS.md and glossary currency
- Organize docs and scripts for discoverability

**When to Use**:
- After adding new skills or docs
- When knowledge graph queries start failing
- Before onboarding new team members
- When codebase organization drifts

**Pattern**:
1. Run graphify skill on codebase
2. Review graph for missing or misplaced nodes
3. Update documentation and skill files
4. Verify search tools still work