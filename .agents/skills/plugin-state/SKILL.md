# Plugin-State Skill

**Purpose**: Manage the Vantage plugin state including module enablement, favorites, and thresholds.

**Ladder** (Ponytail intensity: full):
1. **Search** - find state management code using search_graph
2. **Read** - read narrow code snippets with get_code_snippet
3. **Write** - make minimal changes following ponytail principle
4. **Verify** - run `./bin/tpl check` to verify quality gate passes

**Key Functions**:
- `defaults()` - return default state dictionary
- `read_state()` - read state from JSON file with defaults fallback
- `write_state(value)` - write state to JSON atomically
- `module_data(module, state)` - get data for a specific module

**State Structure**:
- `version` - integer schema version
- `onboardingComplete` - boolean onboarding flag
- `compact` - boolean for compact view mode
- `activeCategory` - string for active category filter
- `modules` - dict of module enabled/installed/favorite status
- `alerts` - dict of alert enablement (cpu, temperature, memory, disk)
- `thresholds` - dict of threshold values (cpu, temperature, memory, disk)
- `shelf` - list of shelf items
- `clipboard` - list of clipboard history entries
- `quickToggles` - dict of quick toggle states

**Usage**:
- Initialize state: `defaults()`
- Read current state: `read_state()`
- Update module enablement: `state["modules"][module_id]["enabled"] = True/False`
- Write updated state: `write_state(state)`