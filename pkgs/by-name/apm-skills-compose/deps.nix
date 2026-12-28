# apm-deps-<digest>: every remote apm dependency the first-party plugin
# manifests declare, downloaded by `apm lock` into one fixed-output derivation
# (design D1). The name carries the guard's digest of the remote entries and
# apm's version (design D2), so a pin or apm change without an apmDepsHash
# update fails with a hash mismatch instead of reusing a stale output.
{
  lib,
  runCommand,
  apm,
  git,
  cacert,
  jq,
  yq-go,
  apmDepsHash,
}:
let
  pluginGroups = import ../../../modules/lib/_plugin-groups.nix;
  pluginsDir = pluginGroups.root;
  # Every skill group, independent of the compose's firstPartyPackages, so a
  # narrowed package list cannot change the content under an unchanged name.
  manifests = lib.genAttrs (builtins.filter (
    p: builtins.pathExists (pluginsDir + "/${p}/apm.yml")
  ) pluginGroups.skills) (p: builtins.readFile (pluginsDir + "/${p}/apm.yml"));
  guard = import ./guard.nix { inherit lib; } {
    inherit manifests;
    apmVersion = apm.version;
  };
  plugins = builtins.path {
    path = pluginsDir;
    name = "apm-plugins";
  };
  # Design D3, rule 5, for the repositories consumed one skill directory at a
  # time from a flat skills/ directory: the declared skills plus the ones
  # deliberately withheld here equal upstream skills/ at the declared commit. A
  # bump that adds or removes an upstream skill therefore fails until a group
  # apm.yml or this table names it. Upstream's listing needs the network, so the
  # rule runs here; nothing it produces reaches $out, so the output hash is
  # unaffected.
  listedRepos = {
    "obra/superpowers".withheld = [ ];
    # autosync-ic-skills and autoupgrade-icp-cli are one-time installers of a
    # Claude Code SessionStart hook that runs a curl-driven script on every
    # session: the first rewrites .claude/skills from
    # skills.internetcomputer.org, the second upgrades the icp and ic-wasm
    # binaries. The skills are pinned here instead, and icp, ic-wasm and mops
    # come from pkgs/by-name/icp-cli-bin, ic-wasm-bin and mops-bin.
    # motoko-commandments asks to be loaded for all Motoko work. There it
    # starts three verifying agents for every migration and moves a project
    # from moc 1 to moc 2 first. Its rule on parentheses contradicts
    # writing-motoko, which is delivered.
    "dfinity/icskills".withheld = [
      "autosync-ic-skills"
      "autoupgrade-icp-cli"
      "motoko-commandments"
    ];
    "namespacelabs/agent-skills".withheld = [ "devboxes" ];
  };
  listRule =
    repo:
    { withheld }:
    let
      declaredDeps = builtins.filter (d: d.repo == repo) guard.remoteDeps;
      ref = lib.head guard.refsByRepo.${repo};
      dir = "$TMPDIR/list/${repo}";
    in
    lib.optionalString (declaredDeps != [ ]) ''
      expected=${
        lib.escapeShellArg (
          lib.concatStringsSep "\n" (
            lib.sort lib.lessThan (map (d: lib.removePrefix "skills/" d.path) declaredDeps ++ withheld)
          )
        )
      }
      git init -q "${dir}"
      git -C "${dir}" fetch -q --depth 1 --filter=blob:none https://github.com/${repo} ${ref}
      upstream=$(git -C "${dir}" ls-tree -d --name-only ${ref} skills/ | sed 's|^skills/||' | LC_ALL=C sort)
      if [ "$expected" != "$upstream" ]; then
        echo "apm-deps: ${repo} skills declared in the plugin apm.yml files plus those withheld in deps.nix differ from upstream skills/ at ${ref}:" >&2
        diff <(printf '%s\n' "$expected") <(printf '%s\n' "$upstream") >&2 || true
        exit 1
      fi
    '';

  mattpocock = builtins.filter (d: d.repo == "mattpocock/skills") guard.remoteDeps;
  flowSequence = s: map lib.trim (lib.splitString "," (lib.head (builtins.match "\\[(.*)]" s)));

  # Design D7, G2: the declared mattpocock skills equal the skills of upstream's
  # .claude-plugin/plugin.json at the declared commit. Like the skills/ list
  # rule, it reads the network and writes nothing to $out.
  mattpocockListRule = lib.optionalString (mattpocock != [ ]) ''
    mp_ref=${lib.escapeShellArg (lib.head guard.refsByRepo."mattpocock/skills")}
    declared=${
      lib.escapeShellArg (
        lib.concatStringsSep "\n" (
          lib.sort lib.lessThan (lib.concatMap (d: flowSequence (d.skills or "[]")) mattpocock)
        )
      )
    }
    git init -q "$TMPDIR/mp"
    git -C "$TMPDIR/mp" fetch -q --depth 1 --filter=blob:none https://github.com/mattpocock/skills "$mp_ref"
    upstream=$(git -C "$TMPDIR/mp" show "$mp_ref:.claude-plugin/plugin.json" | jq -r '.skills[] | split("/") | last' | LC_ALL=C sort)
    if [ "$declared" != "$upstream" ]; then
      echo "apm-deps: mattpocock/skills skills declared in the plugin apm.yml files differ from upstream .claude-plugin/plugin.json at $mp_ref:" >&2
      diff <(printf '%s\n' "$declared") <(printf '%s\n' "$upstream") >&2 || true
      exit 1
    fi
  '';

  # apm writes a commit-prefix version such as 0497524 or 1e5aae3 as a plain
  # scalar, which a YAML loader may resolve as an octal int, an int or a float.
  # yq-go re-emits every scalar as apm wrote it, which tests.lock-filter holds.
  lockFilter = ''del(.generated_at, .apm_version) | .dependencies |= map(select(.source != "local"))'';

  lockFilterTest =
    runCommand "apm-deps-lock-filter-test"
      {
        nativeBuildInputs = [ yq-go ];
        fixture = ''
          lockfile_version: '1'
          generated_at: '2026-01-01T00:00:00+00:00'
          apm_version: 0.0.0
          dependencies:
            - repo_url: owner/octal-like
              resolved_commit: 04975245fb55e2e1fac3f5bc8781d1c1f27a3d24
              version: 0497524
            - repo_url: owner/int-like
              resolved_commit: 16975210b87cf9cf2b256035e1526b366586add2
              version: 1697521
            - repo_url: owner/float-like
              resolved_commit: 1e5aae3000000000000000000000000000000000
              version: 1e5aae3
            - repo_url: owner/quoted
              resolved_commit: 0123456000000000000000000000000000000000
              version: '0123456'
            - repo_url: _local/group
              source: local
        '';
        expected = ''
          lockfile_version: '1'
          dependencies:
            - repo_url: owner/octal-like
              resolved_commit: 04975245fb55e2e1fac3f5bc8781d1c1f27a3d24
              version: 0497524
            - repo_url: owner/int-like
              resolved_commit: 16975210b87cf9cf2b256035e1526b366586add2
              version: 1697521
            - repo_url: owner/float-like
              resolved_commit: 1e5aae3000000000000000000000000000000000
              version: 1e5aae3
            - repo_url: owner/quoted
              resolved_commit: 0123456000000000000000000000000000000000
              version: '0123456'
        '';
        passAsFile = [
          "fixture"
          "expected"
        ];
      }
      ''
        yq ${lib.escapeShellArg lockFilter} "$fixturePath" > filtered.yaml
        grep -n 'version:' filtered.yaml
        if ! diff -u "$expectedPath" filtered.yaml; then
          echo "lock-filter: the filter changed the lockfile beyond dropping generated_at, apm_version and local entries" >&2
          exit 1
        fi
        touch "$out"
      '';
in
runCommand "apm-deps-${guard.digest}"
  {
    nativeBuildInputs = [
      apm
      git
      cacert
      jq
      yq-go
    ];
    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = apmDepsHash;
    passthru = {
      inherit guard;
      tests.lock-filter = lockFilterTest;
    };
  }
  ''
    export HOME=$TMPDIR/home APM_CACHE_DIR=$TMPDIR/apm-cache APM_E2E_TESTS=1
    mkdir -p "$HOME" w && cd w
    for d in ${plugins}/*/; do
      n=$(basename "$d")
      if [ -d "$d/.apm/skills" ]; then
        cp -RL "$d" "./$n"
        chmod -R u+w "./$n"
      fi
    done
    {
      printf 'name: apm-skills-consumer\nversion: 0.0.0\ntype: skill\ndependencies:\n  apm:\n'
      for d in */; do printf '    - ./%s\n' "''${d%/}"; done
      printf '  mcp: []\n'
    } > apm.yml
    apm lock -t agent-skills,claude

    ${lib.concatStrings (lib.mapAttrsToList listRule listedRepos)}
    ${mattpocockListRule}

    rm -rf apm_modules/_local
    mkdir "$out"
    cp -R apm_modules "$out/apm_modules"
    yq ${lib.escapeShellArg lockFilter} apm.lock.yaml > "$out/apm.lock.yaml"
  ''
