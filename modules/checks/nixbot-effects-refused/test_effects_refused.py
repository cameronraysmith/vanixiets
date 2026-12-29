"""No effect of a public project starts on magnetite's nixbot."""

import asyncio
import json
import os
from pathlib import Path
from types import SimpleNamespace

import pytest
from nixbot import effects

SERVER = json.loads(Path(os.environ["SERVER"]).read_text())
KINDS = {
    "run_effect": ("deploy",),
    "run_event_effect": ("build_finished", "deploy", {}),
    "run_scheduled_effect": ("nightly", "deploy"),
}


def run(tmp_path, monkeypatch, repository, kind):
    """Whether an effect of this repository starts, and what its log says."""
    (tmp_path / "file").write_text("{}")
    monkeypatch.setenv("CREDENTIALS_DIRECTORY", str(tmp_path))
    for name, value in SERVER["environment"].items():
        monkeypatch.setenv(name, value)
    started = []

    async def planted(*args):
        started.append(args)

    monkeypatch.setattr(f"nixbot_effects.{kind}", planted)
    owner, repo = repository.split("/")
    context = effects.effects_context(
        SimpleNamespace(
            effects_per_repo_secrets=dict.fromkeys(SERVER["secretFiles"], "file"),
            effects_extra_sandbox_paths=[],
            effects_mountables_file=None,
            effects_extra_nix_options={},
            url="http://localhost",
        ),
        SimpleNamespace(
            name=repository,
            forge="github",
            owner=owner,
            repo=repo,
            default_branch="main",
            id=1,
        ),
        worktree_path=tmp_path,
        rev="0" * 40,
        branch="main",
        git_token="forge-token",
        task_token="task-token",
    )
    log = []

    async def write(data):
        log.append(data)

    succeeded = asyncio.run(getattr(effects, kind)(context, *KINDS[kind], write))
    assert succeeded == bool(started)
    return bool(started), b"".join(log).decode()


@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize("repository", SERVER["refused"])
def test_a_project_starts_none(tmp_path, monkeypatch, repository, kind):
    started, log = run(tmp_path, monkeypatch, repository, kind)
    assert not started
    assert f"runs no effects for {repository}" in log


@pytest.mark.parametrize("kind", KINDS)
def test_it_would_start_without_the_setting(tmp_path, monkeypatch, kind):
    monkeypatch.setitem(SERVER, "environment", {})
    assert run(tmp_path, monkeypatch, "sciexp/ironstar", kind)[0]


@pytest.mark.parametrize("kind", KINDS)
def test_orbifold_starts_its_own(tmp_path, monkeypatch, kind):
    assert run(tmp_path, monkeypatch, "sciexp/orbifold", kind)[0]
