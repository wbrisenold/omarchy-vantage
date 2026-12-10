#!/usr/bin/env bash
# Initialise a repository from the agent engineering template
set -euo pipefail

# Set project identity
PROJECT_NAME="${1:-my-project}"
TEMPLATE="https://github.com/wbrisenold/agent-engineering-template"

echo "Initialising ${PROJECT_NAME} from template..."

# Clone the template (this would be done via GitHub "Use this template")
# For now, set up the canonical structure

# Create AGENTS.md if not exists
if [ ! -f "AGENTS.md" ]; then
    echo "Creating AGENTS.md..."
    cat > AGENTS.md << 'AGENTS_EOF'
# Agent Instructions

## Project Identity
- **Name**: ${PROJECT_NAME}
- **Purpose**: TODO: describe project purpose
- **Author**: TODO: add author

## Skills
This project uses engineering skills for code generation.

## Workflow
1. Discovery → search_graph
2. Specification → tickets
3. Implementation → executor
4. Review → reviewer
5. Retrospective → caveman-review

## Commands
- `./bin/tpl check` - quality gate
- `./bin/tpl bootstrap` - set up prerequisites
- `./bin/tpl doctor` - environment check

AGENTS_EOF
fi

# Create skills-lock.json if not exists
if [ ! -f ".agents/skills/skills-lock.json" ]; then
    echo "Creating skills-lock.json..."
    mkdir -p .agents/skills
    cat > .agents/skills/skills-lock.json << 'LOCK_EOF'
{
  "skills": {
    "ponytail": {"version": "1.0.0", "installed": true},
    "caveman": {"version": "1.0.0", "installed": true},
    "rTK": {"version": "1.0.0", "installed": true}
  }
}
LOCK_EOF
fi

# Create config/project.env if not exists
if [ ! -f "config/project.env" ]; then
    echo "Creating config/project.env..."
    mkdir -p config
    cat > config/project.env << 'ENV_EOF'
# Project environment configuration
LANGUAGE=python
PROJECT_NAME=${PROJECT_NAME}
TEMPLATE=${TEMPLATE}
SKILLS_LOCK=.agents/skills/skills-lock.json
ENV_EOF
fi

# Create .env.example if not exists
if [ ! -f ".env.example" ]; then
    echo "Creating .env.example..."
    cat > .env.example << 'EXAMPLE_EOF'
# Example environment variables
PROJECT_NAME=${PROJECT_NAME}
TEMPLATE=${TEMPLATE}
SKILLS_LOCK=.agents/skills/skills-lock.json
EXAMPLE_EOF
fi

# Create GLOSSARY.md if not exists
if [ ! -f "GLOSSARY.md" ]; then
    echo "Creating GLOSSARY.md..."
    cat > GLOSSARY.md << 'GLOSSARY_EOF'
# Glossary

**Project** - TODO: describe project name and purpose
**Language** - TODO: describe project language
**License** - TODO: describe project license
GLOSSARY_EOF
fi

# Create .agents/roles/ if not exists
if [ ! -d ".agents/roles" ]; then
    echo "Creating .agents/roles..."
    mkdir -p .agents/roles
fi

# Create key role files
for role in orchestrator auditor reviewer researcher librarian thinker executor context-manager; do
    if [ ! -f ".agents/roles/${role}.md" ]; then
        echo "Creating .agents/roles/${role}.md..."
        mkdir -p .agents/roles
        cat > ".agents/roles/${role}.md" << "ROLE_EOF"
# ${role}

**Purpose**: TODO: describe role purpose

**Key Responsibilities**:
- TODO: list responsibilities

**When to Use**:
- TODO: describe usage scenario

**Pattern**:
1. TODO: describe pattern steps
ROLE_EOF
    fi
done

echo "Initialisation complete."
echo "Run './bin/tpl check' to verify quality gate passes."
echo "Run './bin/tpl help' to see available commands."