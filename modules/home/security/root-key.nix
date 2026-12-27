# The root secrets key's tooling in the home of the account that holds one of
# its YubiKeys at a workstation (flake.fleet.hosts.<host>.users.<account>
# .rootKey, lib/host-users.nix). The root identity file stays apart from the
# default key file because sops loads every identity source it finds, so a
# root stub there would make every sops call try the YubiKey. For the same
# reason, no session variable may point sops at the root identity file.
#
# The identity file is the stub age-plugin-yubikey wrote for that YubiKey,
# committed as root-key/<serial>.txt; it names no secret, only the key.
{ config, lib, ... }:
let
  # age-plugin-yubikey's stub (src/key.rs at v0.6.0) is the bech32 encoding,
  # BIP 173's checksum with no length limit, of the serial as four bytes
  # little-endian, the PIV slot byte and the key's binding.
  charset = lib.stringToCharacters "qpzry9x8gf2tvdw0s3jn54khce6mua7l";
  charValue = lib.listToAttrs (lib.imap0 (i: c: lib.nameValuePair c i) charset);
  generator = [
    996825010
    642813549
    513874426
    1027748829
    705979059
  ];
  polymod = lib.foldl' (
    chk: v:
    lib.foldl' (
      c: i:
      if builtins.bitAnd (chk / 33554432) (lib.elemAt [ 1 2 4 8 16 ] i) != 0 then
        builtins.bitXor c (lib.elemAt generator i)
      else
        c
    ) (builtins.bitXor (builtins.bitAnd chk 33554431 * 32) v) (lib.range 0 4)
  ) 1;
  # Five-bit groups to bytes; the leftover bits must be fewer than five and zero.
  toBytes =
    groups:
    let
      r =
        lib.foldl'
          (
            s: g:
            let
              acc = s.acc * 32 + g;
              n = s.n + 5;
              shift = lib.elemAt [ 1 2 4 8 16 ] (n - 8);
            in
            if n >= 8 then
              {
                bytes = s.bytes ++ [ (acc / shift) ];
                acc = lib.mod acc shift;
                n = n - 8;
              }
            else
              s // { inherit acc n; }
          )
          {
            bytes = [ ];
            acc = 0;
            n = 0;
          }
          groups;
    in
    if r.n < 5 && r.acc == 0 then r.bytes else null;
  decode =
    line:
    let
      parts = lib.splitString "1" (lib.toLower line);
      hrp = lib.stringToCharacters (lib.concatStringsSep "1" (lib.init parts));
      data = lib.stringToCharacters (lib.last parts);
      values = map (c: charValue.${c}) data;
      expanded =
        map (c: lib.strings.charToInt c / 32) hrp
        ++ [ 0 ]
        ++ map (c: builtins.bitAnd (lib.strings.charToInt c) 31) hrp;
      bytes = toBytes (lib.take (lib.length values - 6) values);
    in
    if
      lib.length parts < 2
      || lib.length data < 6
      || !lib.all (c: charValue ? ${c}) data
      || polymod (expanded ++ values) != 1
      || bytes == null
      || lib.length bytes < 5
    then
      null
    else
      lib.foldr (b: s: b + 256 * s) 0 (lib.take 4 bytes);

  # The problems of a root identity file's text for the YubiKey `serial`;
  # no message quotes a line, since a wrong file may hold a private key.
  stubProblems =
    { text, serial }:
    let
      lines = map (lib.removeSuffix "\r") (lib.splitString "\n" text);
      stubs = lib.filter (lib.hasPrefix "AGE-PLUGIN-YUBIKEY-1") lines;
      held = decode (lib.head stubs);
    in
    lib.optional (lib.length stubs != 1)
      "holds ${toString (lib.length stubs)} AGE-PLUGIN-YUBIKEY-1 lines; a root identity file holds exactly one"
    ++ lib.optional (lib.any (lib.hasInfix "AGE-SECRET-KEY-") lines) "holds an AGE-SECRET-KEY- line, a private key"
    ++ lib.optionals (lib.length stubs == 1) (
      if held == null then
        [
          "its AGE-PLUGIN-YUBIKEY-1 line is not a valid stub (a character outside bech32, a failed checksum, or too short)"
        ]
      else
        lib.optional (
          held != serial
        ) "its stub is for the YubiKey with serial ${toString held}, not rootKey.serial ${toString serial}"
    );
in
{
  flake.lib.rootKeyStubProblems = stubProblems;

  flake.attachmentFieldParts.rootKey = rootKey: [
    config.flake.modules.homeManager.root-key
    { vanixiets.rootKey.serial = rootKey.serial; }
  ];

  flake.modules.homeManager.root-key =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.rootKey;
      stubFile = ./root-key + "/${toString cfg.serial}.txt";
      stubCommitted = builtins.pathExists stubFile;
      problems = lib.optionals stubCommitted (stubProblems {
        text = builtins.readFile stubFile;
        inherit (cfg) serial;
      });
      defaultKeyFile = "${config.xdg.configHome}/sops/age/keys.txt";
      sopsVariables = [
        "SOPS_AGE_KEY_FILE"
        "SOPS_AGE_KEY"
        "SOPS_AGE_KEY_CMD"
      ];
      setVariables = lib.filter (v: config.home.sessionVariables ? ${v}) sopsVariables;
    in
    {
      options.vanixiets.rootKey = {
        identityFile = lib.mkOption {
          type = lib.types.str;
          default = "${config.xdg.configHome}/sops/age/root.txt";
          defaultText = lib.literalExpression ''"''${config.xdg.configHome}/sops/age/root.txt"'';
          description = "Where the root identity's plugin stub is kept. Never the default sops key file.";
        };
        serial = lib.mkOption {
          type = lib.types.ints.positive;
          description = "The serial of the YubiKey whose committed stub, root-key/<serial>.txt, is rendered at identityFile; the attachment's rootKey.serial.";
        };
      };

      config = {
        home.packages = [
          pkgs.age-plugin-yubikey
          (pkgs.with-sops-identity.override { inherit (cfg) identityFile; })
        ];

        home.file.root-key-stub = lib.mkIf stubCommitted {
          target = cfg.identityFile;
          source = stubFile;
        };

        # gpg-agent's scdaemon would otherwise claim the YubiKey's USB
        # interface itself, or open it through pcscd exclusively.
        programs.gpg.scdaemonSettings = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          disable-ccid = true;
          pcsc-shared = true;
        };

        assertions = [
          {
            assertion = cfg.identityFile != defaultKeyFile && cfg.identityFile != config.sops.age.keyFile;
            message = "root-key: vanixiets.rootKey.identityFile (${cfg.identityFile}) is the default sops key file (${defaultKeyFile}) or sops.age.keyFile (${config.sops.age.keyFile}); every sops call would then try the YubiKey.";
          }
          {
            assertion = stubCommitted;
            message = "root-key: no stub is committed for the YubiKey with serial ${toString cfg.serial}; expected modules/home/security/root-key/${toString cfg.serial}.txt.";
          }
        ]
        ++ map (p: {
          assertion = false;
          message = "root-key: modules/home/security/root-key/${toString cfg.serial}.txt ${p}.";
        }) problems
        ++ [
          {
            assertion = setVariables == [ ];
            message = "root-key: home.sessionVariables sets ${lib.concatStringsSep ", " setVariables}; no session variable may point sops at an identity, so the root identity is used only on request.";
          }
        ];
      };
    };
}
