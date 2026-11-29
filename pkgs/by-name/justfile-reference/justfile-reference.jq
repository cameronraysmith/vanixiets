# Renders `just --dump --dump-format json` as the recipe reference page: the
# public recipes of the root and of every module, each with its parameters and
# doc comment.

def cell: gsub("\\|"; "\\|");

def text: cell | gsub("<"; "&lt;") | gsub(">"; "&gt;") | gsub("\\*"; "\\*");

def code: if . == "" then "" else "`" + cell + "`" end;

def expression:
  if type == "string" then "\"" + . + "\""
  elif .[0] == "evaluate" then "$(" + .[1] + ")"
  elif .[0] == "variable" then .[1]
  elif .[0] == "concatenate" then (.[1] | expression) + " + " + (.[2] | expression)
  else "<expression>"
  end;

def default_value: if type == "array" and .[0] == "concatenate" then "(" + expression + ")" else expression end;

def parameter:
  if .long != null then
    if .value != null then "[--" + .long + "]" else "[--" + .long + " " + .name + "]" end
  else
    ({ plus: "+", star: "*" }[.kind] // "") + .name
    + (if .default != null then "=" + (.default | default_value) else "" end)
  end;

def table($prefix):
  [
    "| Recipe | Parameters | Description |",
    "|--------|------------|-------------|",
    (
      .recipes | to_entries | sort_by(.key)[] | .value | select(.private | not)
      | "| " + ("just " + $prefix + .name | code)
        + " | " + ([.parameters[] | parameter] | join(" ") | code)
        + " | " + (.doc // "" | text) + " |"
    )
  ]
  | join("\n");

def modules($prefix):
  [
    .modules | to_entries | sort_by(.key)[]
    | .key as $name
    | .value
    | "## " + $prefix + $name + "\n\n"
      + (if .doc then (.doc | text) + "\n\n" else "" end)
      + table($prefix + $name + " ")
      + (if (.modules | length) > 0 then "\n\n" + modules($prefix + $name + " ") else "" end)
  ]
  | join("\n\n");

[
  "---",
  "title: Justfile Recipes",
  "description: Every public justfile recipe with its parameters and description, generated from the justfile",
  "sidebar:",
  "  order: 4",
  "---",
  "",
  "This page is generated from `just --dump --dump-format json` by `just docs reference` (`pkgs/by-name/justfile-reference`), and `checks.x86_64-linux.justfile-reference-fresh` fails while it differs from the justfile.",
  "A recipe's description is its doc comment, so change the recipe rather than this page.",
  "`just --list` lists the root recipes and the modules, and `just <module>` lists a module's recipes.",
  "",
  "## Root recipes",
  "",
  table(""),
  "",
  modules(""),
  "",
  "## See also",
  "",
  "- [Testing Guide](/about/contributing/testing/) - How to run tests and testing philosophy",
  "- [Test Harness Reference](/development/traceability/test-harness/) - CI-local parity matrix",
  "- [Flake Apps](/reference/flake-apps/) - Flake app reference",
  "- [CI Jobs](/reference/ci-jobs/) - CI job to recipe mapping",
  "- [Getting Started](/guides/getting-started/) - Initial setup guide"
]
| join("\n")
