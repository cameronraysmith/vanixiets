## REMOVED Requirements

### Requirement: The stibnite session modules' file name matches its keys

**Reason**: the stibnite session key is withdrawn, and `modules/system/stibnite-session.nix` with both modules it defined is deleted.

**Migration**: none. Nothing used the key; build access to stibnite is the `nix-builders` service's grpc transport.
