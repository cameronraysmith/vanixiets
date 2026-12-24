---
name: meta-load-cc-docs
description: Fetch or scrape the latest version of Claude Code documentation using firecrawl if available.
disable-model-invocation: true
---
Fetch or scrape, using firecrawl if available, the latest version of the Claude Code documentation:

## Claude Code product documentation

### Core features
- `https://code.claude.com/docs/en/sub-agents` - Sub-agents (spawning, configuration, built-in agents)
- `https://code.claude.com/docs/en/skills` - Agent Skills (SKILL.md files, tool restrictions, progressive disclosure)
- `https://code.claude.com/docs/en/slash-commands` - Slash commands (built-in and custom)
- `https://code.claude.com/docs/en/memory` - Memory management (CLAUDE.md hierarchy, imports)
- `https://code.claude.com/docs/en/settings` - Settings and available tools
- `https://code.claude.com/docs/en/mcp` - MCP server integration

### Extensibility
- `https://code.claude.com/docs/en/plugins` - Plugin system (creating custom plugins)
- `https://code.claude.com/docs/en/plugins-reference` - Plugin reference (schemas, CLI commands)
- `https://code.claude.com/docs/en/hooks-guide` - Hooks guide (getting started with lifecycle hooks)
- `https://code.claude.com/docs/en/hooks` - Hooks reference (PreToolUse, PostToolUse, SessionStart, Stop)
- `https://code.claude.com/docs/en/headless` - Agent SDK (programmatic usage from CLI, Python, TypeScript)

### Security and execution
- `https://code.claude.com/docs/en/sandboxing` - Sandboxing (filesystem/network isolation, bubblewrap, Seatbelt)
- `https://code.claude.com/docs/en/checkpointing` - Checkpointing (automatic edit tracking and rewinding)

### Reference
- `https://code.claude.com/docs/en/cli-reference` - CLI reference (command-line flags and options)
- `https://code.claude.com/docs/en/interactive-mode` - Interactive mode (keyboard shortcuts, input modes, Vim motions)

## Model guidance
- `https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices` - Prompting best practices for current Claude models
- `https://platform.claude.com/docs/en/models/overview` - Models overview; also scrape the what's-new page of the model in use

## Engineering best practices
- `https://www.anthropic.com/engineering/claude-code-best-practices` - Claude Code best practices
- `https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents` - Long-running agent harness patterns

Use this information when working on Claude Code itself, or on the settings, skills, hooks and instruction files it reads, to be up to date on its documentation and best practices.
It describes Claude Code and not necessarily the program you are running in: take that program's tools, settings and commands from its own documentation.
