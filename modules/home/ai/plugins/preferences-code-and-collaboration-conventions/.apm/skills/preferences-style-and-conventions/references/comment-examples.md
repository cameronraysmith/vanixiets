# Code comments: examples and excuses

Read this when you want to write a comment and are not sure that it qualifies, or when a comment gate has blocked one.
The rules are in `SKILL.md` §"Code comments".

## Examples

| Written | Instead |
| --- | --- |
| `# The hand-off to the gateway (design D4).` above `handoffWithoutClientCert` | Nothing: the attribute name and `clause.handoff` say it, and the design's reasoning stays in its design file. |
| `# CI: median 130 s, slowest 563 s, 576 runs in 30 days` above `worker-arm64.class = "medium";` | The class alone; the durations and their window go in the commit message. |
| `# Size classes (size-class design D1, D2): the median of the CI's uncached runs of at least 1 s, read 2024-03-11 (logs/durations-20240311.log).` | How a class is chosen, once, in the `sizeClasses` option's description; the date and the log in the commit message. |
| `# Whether the host runs the gateway.` above the argument `gateway ? false,` | Rename the argument `runsGateway ? false` and write no comment. |
| A twelve-line header opening `# Behavioural check of retry-upload.patch (F12): in every build …` that retells the cases and the mutants | One line saying what the check fails on; the cases are in `test_retry_upload.py`, the mutants in `mutants`, the rest in the commit message. |
| `# … a standalone check judging every peer cost 454 MB of evaluation for its drvPath and was replaced by it.` | `# Judge in the machine checks, which already evaluate each configuration; a standalone check over every peer costs far more evaluation.` The figure and the replaced check go in the commit message. |

## Excuses

| What you will tell yourself | The answer |
| --- | --- |
| "This records why the design chose X." | The design file records it; the comment states only the constraint the choice leaves on the next edit. |
| "The next reader will want the benchmark." | The commit message has it, and `git blame` on the line leads there. |
| "It is only a pointer to the task." | A reader of the file cannot open it; state what it stood for, or nothing. |
| "Without the date nobody knows if it is still true." | A comment states what holds now; the commit that made it true carries the date. |
| "It is a docstring, not a comment." | Docstrings, documentation comments and comments in embedded scripts are held to the same limits. |
| "The code is too subtle to follow without it." | Rename, retype or extract until it is not, then see what is left to say. |
