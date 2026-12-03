set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list planning

# The recipes run the planning-diagrams flake app (pkgs/by-name/planning-diagrams); see docs/notes/planning/README.md.

[doc('Validate both LikeC4 planning projects under docs/notes/planning/diagrams')]
validate:
    {{ nix_cmd }} run .#planning-diagrams -- validate

[doc('Serve both LikeC4 planning projects on port 5173 of this machine without opening a browser')]
serve:
    {{ nix_cmd }} run .#planning-diagrams -- serve

[doc('Render the plan project views to docs/notes/planning/build/big-picture.pdf, one titled page per view')]
pdf:
    {{ nix_cmd }} run .#planning-diagrams -- pdf

[doc('Write d2 and mermaid copies of both planning projects under docs/notes/planning/build/')]
gen:
    {{ nix_cmd }} run .#planning-diagrams -- gen
