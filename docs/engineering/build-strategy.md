# Build Strategy

## Warm Builds
- Builds are native and incremental
- Dependencies and compiler caches persist
- Cache invalidation listed per resource

## Cache Invalidation
- Source file changes: clean rebuild required
- Dependency upgrades: clean rebuild required
- Config changes: incremental may suffice

## When Clean Build Required
- First build after template switch
- Skill lock file changes
- Major dependency version bumps