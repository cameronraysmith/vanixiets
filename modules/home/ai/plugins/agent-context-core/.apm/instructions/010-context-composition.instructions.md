---
description: How this generated context document is composed from committed instructions fragments, and where to make changes instead of editing it directly.
---

## How this context is composed

This document is generated, and a direct edit to it is silently overwritten at the next composition.
Its sources are the `*.instructions.md` fragments under `.apm/instructions/` in the `agent-context-*` apm packages: `agent-context-core` for every repository, `agent-context-vcs` for git-baseline version control, `agent-context-vcs-jj` for jj mechanics, and any tier a consuming repository adds.
To change what it says, edit the fragment and let composition regenerate the document; within a package the order follows the numeric prefixes, listed explicitly in the composer.
