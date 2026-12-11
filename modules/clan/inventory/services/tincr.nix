# The fleet's tincr mesh, beside ZeroTier until the cutover: every NixOS and
# darwin member of the registry that is enrolled with clan (its machine key is
# committed under sops/machines) is a peer, so a reserved name with no machine,
# such as blackphos, is left out until a machine takes it; members with public
# endpoints are dialled at them. The instance name is
# flake.lib.mesh.instance, which names the network, the key generator and the
# interfaces.
#
# flake.lib.meshHostFiles is every peer's and device's host file as each peer
# renders it (flake.lib.tincrHostFile over the same registry values and the
# public vars), for members outside clan, such as phones, that carry them by
# hand. It is rendered here from the registry, not by the service, so
# flake.lib.meshHostFilesObligations holds every peer's rendered host files
# equal to it on each machine check.
{
  config,
  lib,
  ...
}:
let
  inherit (config.flake.lib)
    hosts
    mesh
    tincrHostFile
    vars
    ;

  peers = lib.filterAttrs (_: host: host.class != "android" && host.enrolled) hosts;

  # Phones, keyed by registry name, each with the Ed25519 public key tincapp
  # generated when it joined by invitation.
  devices = {
    # Joined by invitation through cinnabar on 2026-11-18 (tincapp 0.48).
    pixel11.publicKey = "qmeYsFrBPTxrP0EbvjuIHNI9E7cqtU6Bppq1BuaVHAP";
  };

  peerKey =
    name:
    vars.public {
      machine = name;
      generator = "tincr-${mesh.instance}";
      file = "ed25519_key.pub";
    };

  # A peer's host file from plain data: { address; endpoints; publicKey;
  # meshCrypto; }.
  meshHostFileOf =
    record:
    tincrHostFile {
      inherit (record) address endpoints publicKey;
      pq = record.meshCrypto == "pq";
    };

  meshHostFiles =
    lib.mapAttrs (
      name: host:
      meshHostFileOf {
        inherit (host) address endpoints meshCrypto;
        publicKey = peerKey name;
      }
    ) peers
    // lib.mapAttrs (
      name: device:
      tincrHostFile {
        inherit (hosts.${name}) address;
        inherit (device) publicKey;
      }
    ) devices;

  # Host files as a peer renders them against the expected set, by name.
  mismatches =
    { rendered, expected }:
    map (n: "${n}: in flake.lib.meshHostFiles but not rendered") (
      lib.subtractLists (lib.attrNames rendered) (lib.attrNames expected)
    )
    ++ map (n: "${n}: rendered but not in flake.lib.meshHostFiles") (
      lib.subtractLists (lib.attrNames expected) (lib.attrNames rendered)
    )
    ++ map (n: "${n}: rendered host file differs from flake.lib.meshHostFiles") (
      lib.filter (n: expected ? ${n} && rendered.${n} != expected.${n}) (lib.attrNames rendered)
    );

  meshHostFilesObligations = {
    inherit mismatches;
    failures =
      name: hostConfig:
      lib.optionals (peers ? ${name}) (mismatches {
        rendered = hostConfig.services.tincr.networks.${mesh.instance}.hosts;
        expected = meshHostFiles;
      });
  };
in
{
  flake.lib = {
    inherit meshHostFileOf meshHostFiles meshHostFilesObligations;
  };

  fleetObligations.meshHostFilesObligations.failures = meshHostFilesObligations.failures;

  flake.clan.inventory.instances.${mesh.instance} = {
    module = {
      name = "tincr";
      input = "self";
    };
    # Reading each device's meshCrypto applies the registry's phone assertion
    # in every peer's evaluation.
    roles.peer.settings.devices = lib.mapAttrs (
      name: device: builtins.seq hosts.${name}.meshCrypto device
    ) devices;
    roles.peer.machines = lib.mapAttrs (_: host: {
      settings = {
        inherit (host) endpoints;
        crypto = host.meshCrypto;
      };
    }) peers;
  };

  flake.secretRotation.secrets."vars:tincr-vanixiets" = {
    origin = "generated";
    place = "clan";
    procedure = "regenerate";
    class = "host-identity";
  };
}
