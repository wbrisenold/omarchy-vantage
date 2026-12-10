# Engineering Workflow

## Phases
1. **Discovery** - search_graph for code, understand existing patterns
2. **Prototype** - ponytail mode: smallest complete change
3. **Specification** - define requirements as tickets
4. **Implementation** - write code, follow ponytail ladder
5. **Review** - caveman-review: standards + spec
6. **Retrospective** - evaluate what was learned

## Phase Gates
- Skip phases for trivial changes (1-line fixes, typos)
- All other changes go through full workflow
- Review required before merge
- Retrospective after merge

## Local Build
- `./bin/tpl check` - quality gate
- `./bin/tpl doctor` - environment check
- `./bin/tpl bootstrap` - set up prerequisites and RTK
- Run `scripts/rtk.sh ensure` if RTK not present