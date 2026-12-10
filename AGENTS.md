# Agent Instructions for Vantage Omarchy Plugin

## Overview
Vantage is a control centre in the Omarchy bar, providing system stats, network, audio, processes, display controls and small utilities through a single themed card.

## Project Identity
- **Name**: Vantage for Omarchy
- **Purpose**: System monitoring and control panel plugin for Omarchy
- **Base**: Vorssaint's vantage-utils, ported to Omarchy
- **Author**: wbrisenold

## Skills
This project uses the following engineering skills:
- **Ponytail** - minimal complete changes
- **Caveman** - terse exact reports
- **RTK** - compact command output

## Workflow
1. **Discovery**: search_graph for code discovery
2. **Prototype**: ponytail mode for quick checks
3. **Spec**: define requirements before implementation
4. **Tickets**: break work into tracer-bullet tickets
5. **Implementation**: write code following ponytail ladder
6. **Review**: caveman-review for concise findings
7. **Retrospective**: evaluate what was learned

## Commands
- `./bin/tpl check` - quality gate
- `./bin/tpl bootstrap` - prerequisites
- `./bin/tpl doctor` - environment check
- `./bin/tpl help` - command list

## License
GPL-3.0-or-later - see LICENSE

## Credits
- Vorssaint - original panel design and layout
- Omarchy - shell, plugin API and bar
- Quickshell - QML runtime