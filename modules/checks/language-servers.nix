# Each language server omp is configured for, started from the PATH of the
# crs58 home and required to answer `initialize`. omp itself only looks the
# binary up, so a proxy or launcher that exits at once still counts as available.
#
# The Lean server runs with nixpkgs' Lean as a project's dev shell would supply
# it, because elan's proxy downloads the toolchain a project pins.
{ config, ... }:
let
  flakeLib = config.flake.lib;
  homePath = config.flake.homeConfigurations."crs58@x86_64-linux".config.home.path;
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      # The entries of omp's registry (src/lsp/defaults.json) the home provides
      # a binary for.
      registry = {
        basedpyright = [
          "basedpyright-langserver"
          "--stdio"
        ];
        bashls = [
          "bash-language-server"
          "start"
        ];
        gopls = [
          "gopls"
          "serve"
        ];
        lua-language-server = [ "lua-language-server" ];
        nixd = [ "nixd" ];
        ocamllsp = [ "ocamllsp" ];
        ruff = [
          "ruff"
          "server"
        ];
        rust-analyzer = [ "rust-analyzer" ];
        texlab = [ "texlab" ];
        typescript-native = [
          "tsc"
          "--lsp"
          "--stdio"
        ];
        vscode-css-language-server = [
          "vscode-css-language-server"
          "--stdio"
        ];
        vscode-html-language-server = [
          "vscode-html-language-server"
          "--stdio"
        ];
        vscode-json-language-server = [
          "vscode-json-language-server"
          "--stdio"
        ];
        yamlls = [
          "yaml-language-server"
          "--stdio"
        ];
      };
      argv =
        name: server:
        if server ? command then
          [ server.command ] ++ server.args or [ ]
        else
          registry.${name}
            or (throw "checks.language-servers: ompLanguageServers.${name} has no command and is not in `registry`");
      enabled = lib.filterAttrs (_: server: !(server.disabled or false)) flakeLib.ompLanguageServers;
      servers = registry // lib.mapAttrs argv enabled;
      toJSONFile = name: value: pkgs.writeText name (builtins.toJSON value);
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        language-servers = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        language-servers =
          pkgs.runCommand "language-servers"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.gitMinimal
              ];
            }
            ''
              export HOME=$TMPDIR/home TZDIR=${pkgs.tzdata}/share/zoneinfo
              mkdir -p "$HOME" repository/spec
              git -C repository init -q
              echo 'name = "spec"' > repository/spec/lakefile.toml
              tools=$PATH
              handshake() { python3 ${./language-servers/handshake.py} "$@"; }
              lean() { PATH=${pkgs.lean4}/bin:$PATH "$@"; }

              PATH=${homePath}/bin:$tools
              lean handshake ${toJSONFile "servers.json" servers} repository

              refuses() {
                local label=$1 reason=$2
                shift 2
                if "$@" > refused.log 2>&1 || ! grep -qF "$reason" refused.log; then
                  echo "language-servers: $label was not refused with '$reason':" >&2
                  cat refused.log >&2
                  exit 1
                fi
              }
              first_diagnostics() {
                python3 ${./language-servers/first_diagnostics.py} repository/spec "$@"
              }
              lean first_diagnostics opened lean-language-server
              lean first_diagnostics edited lean-language-server
              lean first_diagnostics hurried lean-language-server
              refuses "lake serve on opening a broken file" "version 1: expected an error" \
                lean first_diagnostics opened lake serve
              refuses "lake serve on breaking a clean file" "version 2: expected an error" \
                lean first_diagnostics edited lake serve
              refuses "lake serve on replacing an unfinished version" "a list for superseded version" \
                lean first_diagnostics hurried lake serve
              PATH=${pkgs.rustup}/bin:$PATH refuses "rustup's rust-analyzer proxy" \
                "rustup could not choose a version of rust-analyzer" \
                handshake ${toJSONFile "rust-analyzer.json" { inherit (servers) rust-analyzer; }} repository
              mkdir empty
              git -C empty init -q
              refuses "a repository without a Lake project" "no Lake project" \
                handshake ${toJSONFile "lean.json" { inherit (servers) lean; }} empty
              mkdir repository/other
              echo 'name = "other"' > repository/other/lakefile.toml
              refuses "a repository with two Lake projects" "several Lake projects" \
                handshake ${toJSONFile "lean.json" { inherit (servers) lean; }} repository
              touch $out
            '';
      };
    };
}
