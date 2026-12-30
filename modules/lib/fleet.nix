# The fleet's label and the private DNS domains its members and services are
# named under; `.internal` is reserved by ICANN for private use.
#
# `domains` is the one list of them. Every member and service has a name under
# each. `domain`, the first, is the one the fleet's own programs use, so another
# order moves them, and removing an entry takes away all names under it.
#
# `siteDomain`, one of them, is the organization's domain, also for its apps and
# books. The member `siteHost` answers every name under it that has no record,
# the bare domain included, so a site needs no entry here
# (modules/nixos/mesh-dns.nix).
#
# Two names that look alike are constants of their own, because state is bound
# to them: the mesh's instance (modules/lib/mesh.nix) and the Matrix server name
# (modules/machines/nixos/cinnabar/matrix.nix).
{ lib, ... }:
let
  label = "vanixiets";
  siteDomain = "sciexp.internal";
  domains = [
    "${label}.internal"
    siteDomain
  ];
in
{
  flake.lib.fleet = {
    inherit label domains siteDomain;
    domain = lib.head domains;
    # The names of a member or a service, in the order of `domains`.
    namesOf = name: map (domain: "${name}.${domain}") domains;
    siteHost = "cinnabar";
  };
}
