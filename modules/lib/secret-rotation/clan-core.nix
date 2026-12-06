{
  # Declared by clan-core's own state-version module on every NixOS machine, not by an instanced service.
  flake.secretRotation.secrets."vars:state-version" = {
    origin = "generated";
    place = "clan";
    class = "identifier";
  };
}
