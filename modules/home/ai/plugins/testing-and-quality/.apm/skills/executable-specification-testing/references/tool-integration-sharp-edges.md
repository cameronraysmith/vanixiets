# Faults between the tools of the contract stack

Read this before installing icontract, icontract-hypothesis, CrossHair, beartype and basedpyright together, or when one of them crashes.
Tried with CPython 3.13, icontract 2.7.3, icontract-hypothesis 1.1.7, crosshair-tool 0.0.118, hypothesis-crosshair 0.0.33, beartype 0.23.1 and basedpyright 1.40.3.

## `import hypothesis` raises AttributeError

Where icontract-hypothesis 1.1.7 is installed, a bare `import hypothesis` fails from Hypothesis 6.137.3 on: `module 'hypothesis.internal.reflection' has no attribute 'extract_lambda_source'`.
Its plugin hook reads a private name that Hypothesis renamed.

Put this module into the test package as `_hypothesis_compat.py`, and import it first in `conftest.py`, before anything that imports Hypothesis:

```python
import os

_previous = os.environ.get("HYPOTHESIS_NO_PLUGINS")
os.environ["HYPOTHESIS_NO_PLUGINS"] = "1"
try:
    from hypothesis.internal import lambda_sources, reflection
finally:
    if _previous is None:
        os.environ.pop("HYPOTHESIS_NO_PLUGINS", None)
    else:
        os.environ["HYPOTHESIS_NO_PLUGINS"] = _previous

if not hasattr(reflection, "extract_lambda_source"):
    reflection.extract_lambda_source = lambda_sources.lambda_description

from hypothesis.entry_points import run

run()
```

- Plugins stay off during the first import, because loading them is what fails; `run()` loads them once the old name is back.
- The shim needs Hypothesis 6.138.9 or later, where `lambda_sources` exists.
  It worked with 6.139.3 and 6.177.3.
- Pin a lower bound, `hypothesis[crosshair]>=6.138.9`, and an upper bound at the newest version you tried, because the shim uses private names.
- `lambda_description` is read without a guard on purpose, so that its disappearance fails loudly.

## `crosshair check` stops with an AssertionError in `pure_importer.py`

`beartype_this_package()` installs an import hook that CrossHair's command does not accept, so checking any module of such a package fails.
Put `@beartype` on the boundary functions instead, or use the Hypothesis backend, `@settings(backend="crosshair")`, which works with the hook.

## Contracts stop being checked after CrossHair is loaded

When CrossHair loads, it replaces icontract's checks with functions that do nothing and calls `deal.disable()`, for the whole process.
The first test that uses `@settings(backend="crosshair")` loads it.
From then on a call that breaks its contract raises nothing, in that test and in every later one, tests with inferred strategies included, so they pass whatever the code does.

- In a test on that backend, assert the postcondition explicitly.
- Run these tests in a process of their own, apart from every test that relies on a contract being enforced.

## basedpyright in strict mode rejects the contract lambdas

Switch off these two rules in `[tool.basedpyright]`, and leave the rest of strict mode on:

```toml
reportUnknownLambdaType = false
reportUnknownArgumentType = false
```
