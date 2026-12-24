# From a package to its source URL

Normalise every result as `SKILL.md` §"Resolving a source URL" says.

## Nix flake inputs

`flake.lock` records the exact source of every input.

```bash
jq -r '.nodes | to_entries[] | .value.locked | select(.type=="github") | "\(.owner)/\(.repo)"' flake.lock
```

- `github` and `gitlab` nodes carry `owner` and `repo`; other types, such as `git` and `tarball`, carry `url`.
- `.nodes.root.inputs` maps an input's name to its node. A value that is a list follows another input's path instead of naming a node.

## Rust (cargo)

```bash
cargo metadata --format-version 1 \
  | jq -r '.packages[] | select(.source!=null) | (.repository // .homepage // .documentation) | select(.!=null)' \
  | sed -E 's#\.git$##; s#/tree/.*$##' | sort -u
```

- Never with `--no-deps`: it drops the packages you are looking for. `--offline` works after `cargo fetch`.
- For a git dependency without `.repository`, take the URL in `.source` (`git+<url>…`) before `.homepage` and `.documentation`.
- Members of the workspace have `.source == null`.

## TypeScript and JavaScript (bun)

```bash
bun pm ls --all                                 # without --all: direct dependencies only
bun pm pkg get dependencies devDependencies
```

- The URL for the installed version stands in `node_modules/<pkg>/package.json`: `.repository`, then `.homepage`, then `.bugs.url`. That is right for an aliased package too. Transitive packages: `node_modules/*/package.json` and `node_modules/@*/*/package.json`.
- `.repository` is an object with `.url`, a string `owner/repo` (GitHub), or a string that begins with `github:`, `gitlab:` or `bitbucket:`.
- `npm view <pkg> repository.url` and `bun pm view` are the last resort: they ask the network for the latest version and are wrong for an alias, such as `vite` installed as `npm:rolldown-vite`.

## Python (uv)

`uv` shows no repository URL. Read the installed package's metadata:

```bash
uv tree --depth 1
rg -N '^Project-URL' .venv/lib/python*/site-packages/<pkg>-*.dist-info/METADATA
```

- Take the first URL on a forge, by its label in this order: source code, source, repository, code, github, homepage, any other.
- For a git dependency the URL stands in `uv.lock`, in `source = { git = "…" }`.
- Not `uv pip list`: it reports the active environment, which can be another interpreter's.
- Some packages declare no source. `https://pypi.org/pypi/<pkg>/json` has the same declared fields, so it helps only when the package is not installed; otherwise search the web or with `gh`.
