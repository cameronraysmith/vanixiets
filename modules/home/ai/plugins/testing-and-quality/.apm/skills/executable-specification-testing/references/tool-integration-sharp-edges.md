# Tool-integration sharp edges

These are the friction points of running the single-contract stack: icontract, icontract-hypothesis, CrossHair, beartype, and basedpyright together.
They were observed with CPython 3.14.2, Hypothesis 6.139.3, basedpyright 1.39.9, crosshair-tool 0.0.107, and icontract-hypothesis 1.1.7; other versions may behave differently.

## beartype's claw hook crashes CrossHair's native importer

`beartype_this_package()` installs a claw import hook whose loader crashes CrossHair's native CLI importer, so `crosshair check` on a package that calls the claw hook fails.
The Hypothesis crosshair *backend* (`@settings(backend="crosshair")`) is unaffected — only the native `crosshair check` CLI checker is.
One resolution is to use explicit `@beartype` decorators on boundary functions, which compose with both the CLI checker and the backend, rather than the package-wide claw hook; if the claw hook is wanted for its coverage, rely on the crosshair backend instead of the native CLI for symbolic checking.
This is why `scaled_rectangle_area` in the SKILL body's worked example carries an explicit `@beartype` rather than depending on `beartype_this_package()`.

## The Hypothesis compatibility shim (renamed private symbol)

icontract-hypothesis reads a private Hypothesis symbol at import time and a recent Hypothesis rename breaks the import outright, poisoning `import hypothesis` itself.
icontract-hypothesis 1.1.7 saves `hypothesis.internal.reflection.extract_lambda_source` before monkeypatching it (Hypothesis issue #2713).
Hypothesis 6.137.3 renamed that helper to `lambda_description` (rename commit 996d7bd1a), and 6.138.9 moved it to `hypothesis.internal.lambda_sources`, so the break begins at 6.137.3 and a version pin such as `<6.140` alone does not avoid it.
Because icontract-hypothesis registers a Hypothesis entry-point hook, the failure fires inside the plugin autoloader: a bare `python -c "import hypothesis"` under 6.139.3 raises `AttributeError` before any user code runs.

One fix is a small module, here `_hypothesis_compat.py`, that reinstalls the old name as an alias for the moved one; it needs Hypothesis 6.138.9 or later:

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

Two details in the shim are load-bearing.
First, it must run before anything imports icontract-hypothesis, for example as the first import of the test package's `conftest.py`.
Second, importing the Hypothesis internals to install the alias would itself fire the plugin autoloader (which imports icontract-hypothesis and reads the missing symbol), so the shim sets `HYPOTHESIS_NO_PLUGINS=1` for the duration of its internal import, restores the previous env value, installs the alias, and only then re-runs `hypothesis.entry_points.run()` so the plugins — icontract-hypothesis, now satisfied, and the CrossHair backend provider — load normally.
The alias install does nothing if a later Hypothesis restores the old name, and reads `lambda_sources.lambda_description` unguarded so that a future Hypothesis dropping *that* name fails loudly rather than aliasing to nothing.

The version range has to match the shim, for example `hypothesis[crosshair]>=6.138.9,<6.140`.
Below 6.138.9 the shim's own import of `lambda_sources` fails; below 6.137.3 the old name still exists and no shim is needed.
The ceiling is the newest version tried with the shim, here 6.139.3, and rises as newer versions are checked.
The alternatives are to drop icontract-hypothesis or to switch to deal; the shim is the one that keeps the single-contract thesis intact under a current Hypothesis.

## The two basedpyright strict relaxations for icontract lambdas

icontract conditions are untyped lambdas, and each `@require(lambda x: ...)` raises exactly two basedpyright strict diagnostics: `reportUnknownLambdaType` and `reportUnknownArgumentType`.
Disable just those two in the `[tool.basedpyright]` table of `pyproject.toml` and leave the rest of strict mode on:

```toml
reportUnknownLambdaType = false
reportUnknownArgumentType = false
```

Disabling only these two is the minimal relaxation that admits the contract lambdas while keeping strict-mode coverage everywhere else; do not reach for a broader `typeCheckingMode` downgrade.
