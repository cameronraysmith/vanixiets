# checks.x86_64-linux.totum-key: the key that a machine makes for totum
# (system/totum-key.nix).
#
# At evaluation, the judge of the fleet obligation `totumKey` runs over
# fixtures. It accepts a marked and an unmarked host, and finds the fault in
# each mutant. The same table states which machine has a key, as a literal.
#
# The build runs the generator's script in an empty folder, twice, with every
# program it can call behind a recorder of arguments and environment.
# totum-key/judge.py then reads both files, computes the fingerprint with
# Python's hashlib, and searches the records and the output for the key. Each
# mutant of the script has to fail with the reason written beside it. The keys
# are made in the sandbox and open nothing.
{
  self,
  config,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib.totumKey) configOf generator problemsOf;
      made = generator pkgs;

      path = "/run/secrets/fixture/key";
      digits = lib.concatStrings (lib.genList (_: "0123abcd") 8);
      accepted = {
        machine = "m";
        marked = [ "p" ];
        generator = {
          share = false;
          files = {
            key = {
              secret = true;
              owner = "p";
              mode = "0400";
            };
            fingerprint.secret = false;
          };
        };
        groups = [ "custodians" ];
        readers = {
          machines = [ "m" ];
          groups = [ "custodians" ];
          users = [ ];
        };
        fingerprint = "sha256:${digits}";
        inherit path;
        text = builtins.toJSON (configOf path);
      };
      fixture = problems: changes: {
        inherit problems;
        host = lib.recursiveUpdate accepted changes;
      };
      withConfig =
        problems: default:
        fixture problems {
          text = builtins.toJSON { default = (configOf path).default // default; };
        };

      # The machines with a key, and the account of each that owns it.
      holders.stibnite = [ "crs58" ];
      marks =
        hosts:
        lib.filterAttrs (_: users: users != [ ]) (
          lib.mapAttrs (
            _: h: lib.attrNames (lib.filterAttrs (_: a: a.totumKey or false) (h.users or { }))
          ) hosts
        );
      marksCase = problems: hosts: {
        judge =
          _: lib.optional (marks hosts != holders) "the marked accounts are ${builtins.toJSON (marks hosts)}";
        inherit problems;
      };
      inherit (config.flake.fleet) hosts;

      cases = {
        markedHost = fixture 0 { };
        unmarkedHost.problems = 0;
        unmarkedHost.host = accepted // {
          marked = [ ];
          generator = null;
        };
        generatorWithoutMark = fixture 1 { marked = [ ]; };
        markWithoutGenerator = fixture 1 { generator = null; };
        shared = fixture 1 { generator.share = true; };
        publicKey = fixture 1 { generator.files.key.secret = false; };
        otherOwner = fixture 1 { generator.files.key.owner = "root"; };
        readableByGroup = fixture 1 { generator.files.key.mode = "0440"; };
        anotherGroupDeclared = fixture 1 {
          groups = [
            "custodians"
            "fleet-deployers"
          ];
        };
        anotherMachineReads = fixture 1 {
          readers.machines = [
            "m"
            "n"
          ];
        };
        aUserReads = fixture 1 { readers.users = [ "p" ]; };
        notCommitted = fixture 1 { readers = null; };
        fingerprintWithoutPrefix = fixture 1 { fingerprint = digits; };
        fingerprintWithLineEnd = fixture 1 { fingerprint = accepted.fingerprint + "\n"; };
        noConfiguration = fixture 1 { text = null; };
        otherFile = withConfig 1 { keyFile = "/no-such-path"; };
        otherAddress = withConfig 1 { address = "https://totum.example.org"; };
        # Also no longer the file of the key, so two problems each.
        relativePath = withConfig 2 { keyFile = "run/secrets/fixture/key"; };
        keyInConfiguration = withConfig 2 { key = "totum_key_${digits}"; };

        holders = marksCase 0 hosts;
        anotherHolder = marksCase 1 (
          lib.recursiveUpdate hosts { magnetite.users.cameron.totumKey = true; }
        );
      };

      # The script with faults, each of which has to change it.
      mutate =
        what: from: to:
        let
          script = lib.replaceStrings from to made.script;
        in
        assert lib.assertMsg (script != made.script) "totum-key: the mutant ${what} changes nothing";
        script;
      atTheEnd = line: made.script + line + "\n";
      mutants = {
        otherPrefix = {
          script = mutate "otherPrefix" [ "totum_key_" ] [ "totum-key-" ];
          reason = "form of the key";
        };
        upperCase = {
          script =
            mutate "upperCase"
              [ "-hex 32 | tr -d '\\n'" "[0-9a-f]" ]
              [ "-hex 32 | tr -d '\\n' | tr a-f A-F" "[0-9A-F]" ];
          reason = "form of the key";
        };
        lineEnd = {
          script = mutate "lineEnd" [ "-hex 32 | tr -d '\\n'" ] [ "-hex 32" ];
          reason = "form of the key";
        };
        fingerprintOfDigits = {
          script =
            mutate "fingerprintOfDigits"
              [ "sha256sum < \"$out/key\"" ]
              [ "cut -d _ -f 3 \"$out/key\" | tr -d '\\n' | sha256sum" ];
          reason = "fingerprint of another text";
        };
        fingerprintWithLineEnd = {
          script =
            mutate "fingerprintWithLineEnd"
              [ "sha256sum < \"$out/key\"" ]
              [ "{ cat \"$out/key\"; echo; } | sha256sum" ];
          reason = "fingerprint of another text";
        };
        fingerprintWithoutPrefix = {
          script = mutate "fingerprintWithoutPrefix" [ "printf sha256:" ] [ ":" ];
          reason = "form of the fingerprint";
        };
        fingerprintLine = {
          script = mutate "fingerprintLine" [ " -f 1 | tr -d '\\n'" ] [ " -f 1" ];
          reason = "form of the fingerprint";
        };
        sameKey = {
          script = mutate "sameKey" [ "openssl rand -hex 32" ] [ "printf '%064d' 7" ];
          reason = "the same key twice";
        };
        inArguments = {
          script = atTheEnd ''test "$(env printf %s "$(< "$out/key")")"'';
          reason = "the key in arguments or environment";
        };
        inEnvironment = {
          script = atTheEnd ''seen="$(< "$out/key")" env true'';
          reason = "the key in arguments or environment";
        };
        inOutput = {
          script = atTheEnd ''cat "$out/key" >&2'';
          reason = "the key in the output";
        };
      };
      unguarded = mutate "unguarded" [ "exit 1" ] [ ":" ];

      file = what: text: pkgs.writeText "totum-key-${what}" text;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.totum-key.class = "small";
      checks.totum-key =
        self.lib.judgeCases
          {
            name = "totum-key";
            judge = case: problemsOf case.host;
            inherit cases;
          }
          (
            pkgs.runCommand "totum-key" { nativeBuildInputs = [ pkgs.python3 ]; } ''
              # Each program in front of its recorder, as clan would offer it:
              # the generator's own inputs, then coreutils.
              mkdir recorders
              for program in ${
                lib.concatMapStringsSep " " (p: "${lib.getBin p}/bin/*") (made.runtimeInputs ++ [ pkgs.coreutils ])
              }; do
                recorder=recorders/$(basename "$program")
                [ -e "$recorder" ] && continue
                {
                  echo '#!${pkgs.runtimeShell}'
                  echo "${pkgs.coreutils}/bin/cat /proc/\$\$/cmdline /proc/\$\$/environ >> \"$PWD/seen\""
                  echo "exec $program \"\$@\""
                } > "$recorder"
                chmod +x "$recorder"
              done

              # An openssl that gives 248 bits and reports success, and one that fails.
              mkdir short failing
              printf '#!%s\nexec %s rand -hex 31\n' ${pkgs.runtimeShell} ${lib.getExe pkgs.openssl} > short/openssl
              printf '#!%s\nexit 1\n' ${pkgs.runtimeShell} > failing/openssl
              chmod +x short/openssl failing/openssl

              # <folder> <script> [<programs that come first>]: as clan runs a generator.
              run() {
                rm -rf "$1"
                mkdir "$1"
                {
                  echo 'set -euo pipefail'
                  echo "PATH=''${3:+$PWD/$3:}$PWD/recorders"
                  cat "$2"
                } > script
                out=$PWD/$1 ${pkgs.runtimeShell} script >> output 2>&1
              }
              # <script>: runs it twice and judges what it made.
              judged() {
                : > seen
                : > output
                run one "$1" && run two "$1" || { echo "the script failed"; return 1; }
                [ -s seen ] || { echo "no program was recorded"; return 1; }
                python3 ${./totum-key/judge.py} one two seen output
              }
              # <script> <openssl>: whether it stops at a source that gives too little.
              stops() { ! run short-run "$1" "$2"; }

              judged ${file "script" made.script}
              for source in short failing; do
                stops ${file "script" made.script} "$source" \
                  || { echo "the script accepts the source '$source'"; exit 1; }
              done
              if stops ${file "unguarded" unguarded} short; then
                echo "the script without its test stops too, so the test shows nothing"
                exit 1
              fi

              ${lib.concatStrings (
                lib.mapAttrsToList (what: m: ''
                  if said=$(judged ${file what m.script}); then
                    echo "the mutant ${what} was accepted"
                    exit 1
                  fi
                  [ "$said" = ${lib.escapeShellArg m.reason} ] \
                    || { echo "the mutant ${what} failed with '$said', not '${m.reason}'"; exit 1; }
                  echo "mutant ${what}: $said"
                '') mutants
              )}
              touch "$out"
            ''
          );
    };
}
