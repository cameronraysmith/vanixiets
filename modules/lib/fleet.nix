# The fleet's label and the private DNS domain its members and services are
# named under; `.internal` is reserved by ICANN for private use.
#
# `siteDomain` is the organization's domain for its apps and books. The member
# `siteHost` answers every name under it, the bare domain included, so a site
# needs no entry here (modules/nixos/mesh-dns.nix).
{ ... }:
let
  label = "vanixiets";
in
{
  flake.lib.fleet = {
    inherit label;
    domain = "${label}.internal";
    siteDomain = "sciexp.internal";
    siteHost = "cinnabar";
  };
}
