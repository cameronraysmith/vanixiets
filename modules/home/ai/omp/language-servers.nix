# The `servers` of omp's lsp.yml. An entry with a `command` is a server omp's
# registry (src/lsp/defaults.json) lacks; one without extends the registry's
# entry, and its rootMarkers replace the registry's, so they repeat them.
#
# omp starts a server only for a file below one of its rootMarkers.
# markdown-oxide indexes every Markdown file under its root, so it starts only
# where a .moxide.toml asks for it.
{ ... }:
let
  repository = [
    ".git"
    ".jj"
  ];
in
{
  flake.lib.ompLanguageServers = {
    basedpyright.rootMarkers = [
      "pyproject.toml"
      "pyrightconfig.json"
      "setup.py"
      "requirements.txt"
    ]
    ++ repository;
    buf = {
      command = "buf";
      args = [
        "lsp"
        "serve"
      ];
      fileTypes = [ ".proto" ];
      rootMarkers = [
        "buf.yaml"
        "buf.work.yaml"
      ]
      ++ repository;
    };
    cue = {
      command = "cue";
      args = [
        "lsp"
        "serve"
      ];
      fileTypes = [ ".cue" ];
      languageId = "cue";
      rootMarkers = [ "cue.mod" ] ++ repository;
    };
    idris2 = {
      command = "idris2-lsp";
      fileTypes = [
        ".idr"
        ".lidr"
      ];
      languageId = "idris2";
      rootMarkers = [ "*.ipkg" ];
    };
    just = {
      command = "just-lsp";
      fileTypes = [
        ".just"
        "justfile"
        ".justfile"
      ];
      languageId = "just";
      rootMarkers = repository;
    };
    lean = {
      command = "lean-language-server";
      fileTypes = [ ".lean" ];
      languageId = "lean4";
      rootMarkers = [
        "lakefile.toml"
        "lakefile.lean"
        "lean-toolchain"
      ];
      # elan downloads a pinned toolchain the first time it is used.
      warmupTimeoutMs = 60000;
    };
    likec4 = {
      command = "likec4";
      args = [
        "lsp"
        "--stdio"
      ];
      fileTypes = [
        ".c4"
        ".likec4"
      ];
      languageId = "likec4";
      rootMarkers = [ "likec4.config.json" ] ++ repository;
    };
    lua-language-server.rootMarkers = [
      ".luarc.json"
      ".luarc.jsonc"
      ".luacheckrc"
      ".stylua.toml"
      "stylua.toml"
    ]
    ++ repository;
    markdown-oxide = {
      command = "markdown-oxide";
      fileTypes = [
        ".md"
        ".markdown"
      ];
      rootMarkers = [ ".moxide.toml" ];
    };
    # It publishes nothing for a file without problems, which omp waits out and
    # reports as a timeout; nixd answers for every Nix file.
    nil.disabled = true;
    nushell = {
      command = "nu";
      args = [ "--lsp" ];
      fileTypes = [ ".nu" ];
      languageId = "nushell";
      rootMarkers = repository;
    };
    texlab.rootMarkers = [
      ".latexmkrc"
      "latexmkrc"
      ".texlabroot"
      "texlabroot"
      "Tectonic.toml"
    ]
    ++ repository;
    tinymist = {
      command = "tinymist";
      args = [ "lsp" ];
      fileTypes = [ ".typ" ];
      languageId = "typst";
      rootMarkers = [ "typst.toml" ] ++ repository;
    };
    tombi = {
      command = "tombi";
      args = [ "lsp" ];
      fileTypes = [ ".toml" ];
      rootMarkers = repository ++ [
        "tombi.toml"
        "Cargo.toml"
        "pyproject.toml"
        "flake.nix"
      ];
    };
  };
}
