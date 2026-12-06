# shellcheck shell=bash
row bootstrap-prep-darwin-ready bootstrap-prep-darwin any
stub xcode-select
stub brew
stub curl
run

row bootstrap-prep-darwin-no-xcode bootstrap-prep-darwin any
stub xcode-select '-p' 2 ''
stub brew
run

row bootstrap-prep-darwin-xcode-install-fails bootstrap-prep-darwin any
stub xcode-select '-p' 2 ''
stub xcode-select '--install' 1 ''
run

row bootstrap-prep-darwin-installs-homebrew bootstrap-prep-darwin any
stub xcode-select
stub curl '-fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh' 0 'echo homebrew installer ran'
run

row bootstrap-prep-darwin-homebrew-fails bootstrap-prep-darwin any
stub xcode-select
stub curl '*' 0 'exit 5'
run
