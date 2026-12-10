# Monitor Skill

**Purpose**: Collect and report system metrics for the Vantage Omarchy plugin.

**Ladder** (Ponytail intensity: full):
1. **Search** - find relevant code sections using search_graph
2. **Read** - read narrow code snippets with get_code_snippet
3. **Write** - make minimal changes following ponytail principle
4. **Verify** - run `./bin/tpl check` to verify quality gate passes

**Key Functions**:
- `metrics()` - collect CPU, memory, disk, network, temperature data
- `temperatures()` - read CPU temperature from hwmon or fan backend
- `processes()` - list running processes sorted by CPU usage

**Usage**:
- Read state: `read_state()` 
- Write state: `write_state(value)`
- Module data: `module_data("monitor", state)`

**Dependencies**:
- `/proc/meminfo`, `/proc/net/dev`, `/proc/uptime`
- `/sys/class/hwmon` for temperature sensors
- `pactl` for audio
- `brightnessctl` for display brightness
- `hyprctl` for window/monitor info