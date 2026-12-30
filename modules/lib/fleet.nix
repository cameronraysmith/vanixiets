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
# `boundNames` are the further names of single services, each a constant beside
# the service, because state is bound to it: the Matrix server name
# (modules/machines/nixos/cinnabar/matrix.nix) and radicle's (radicle.nix there).
# `zones` are the domains that hold any of these names, so the ones a member
# asks the mesh's name services about.
#
# The mesh's instance (modules/lib/mesh.nix) looks like the label and is a
# constant of its own too.
{ config, lib, ... }:
let
  label = "vanixiets";
  siteDomain = "sciexp.internal";
  domains = [ siteDomain ];
  boundNames = {
    matrix = config.flake.lib.matrixServerName;
    radicle = config.flake.lib.radicleName;
  };
  domainOf = name: lib.concatStringsSep "." (lib.tail (lib.splitString "." name));
in
{
  flake.lib.fleet = {
    inherit label domains siteDomain;
    domain = lib.head domains;
    zones = lib.unique (domains ++ map domainOf (lib.attrValues boundNames));
    # The names of a member or a service, in the order of `domains`, and then
    # the one that state is bound to.
    namesOf =
      name:
      map (domain: "${name}.${domain}") domains ++ lib.optional (boundNames ? ${name}) boundNames.${name};
    siteHost = "cinnabar";
    # The domains that the certificates of sshd, nix-builders and otel-collector
    # name their machine under. A list of its own, because the list and its order
    # are what clan compares: a change issues the certificates anew, which needs
    # their authorities' private keys. It must hold every entry of `domains`; an
    # entry that is no longer one of them does no harm.
    certifiedDomains = [
      "vanixiets.internal"
      "sciexp.internal"
    ];
  };
}
