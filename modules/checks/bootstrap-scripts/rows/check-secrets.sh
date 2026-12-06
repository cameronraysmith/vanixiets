# shellcheck shell=bash
row check-secrets-no-key check-secrets any
stub nix
run

row check-secrets-decrypts check-secrets any
agekey
stub nix
run

row check-secrets-cannot-decrypt check-secrets any
agekey
stub nix 'develop *' 1 ''
stub age-keygen '-y *' 0 'age1test'
run

row check-secrets-cannot-decrypt-no-age-keygen check-secrets any
agekey
stub nix 'develop *' 1 ''
run
