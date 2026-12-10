# Ralph - Bounded Autonomous Loop

## One Ticket Per Iteration
- Fresh context per iteration
- Proportionate audit
- Checks run
- One commit only
- Refuses to push or merge

## Loop Flow
1. Pick next ticket from issue tracker
2. Fresh context load
3. proportionate audit
4. Execute work (skill-dependent)
5. Run checks (`./bin/tpl check`)
6. One conventional commit
7. Stop - no automatic push/merge