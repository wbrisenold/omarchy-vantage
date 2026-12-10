# GPU-Profile Skill

**Purpose**: Manage GPU boot profile switching (Intel/AMD) for hybrid graphics systems.

**Ladder** (Ponytail intensity: full):
1. **Search** - find GPU profile code using search_graph
2. **Read** - read narrow code snippets with get_code_snippet
3. **Write** - make minimal changes following ponytail principle
4. **Verify** - run `./bin/tpl check` to verify quality gate passes

**Key Functions**:
- `current_gpu_profile()` - return current profile ("intel" or "amd")
- `reboot_into_gpu_profile(target)` - switch to target profile
- `perform_action(name, args)` - handle GPU profile action commands

**Profile Logic**:
- Check `/proc/cmdline` for `session_restore=amd` flag
- If "amd" profile selected: snapshot windows, run GPU helper with sudo
- If "intel" profile selected: same process with intel flag

**Actions**:
- `gpu-profile <target>` - switch GPU profile (target: "amd" or "intel")
- Related: `open-router`, `open-upstream`, `toggle-idle`, `quick-toggle`

**Dependencies**:
- `/proc/cmdline` - kernel command line
- `/usr/local/bin/omarchy-gpu-profile` - GPU profile helper
- `/usr/bin/sudo` - for profile switch
- `subprocess` - for running helper commands

**Usage**:
- Get current profile: `current_gpu_profile()`
- Switch profile: `reboot_into_gpu_profile("amd")` or `reboot_into_gpu_profile("intel")`