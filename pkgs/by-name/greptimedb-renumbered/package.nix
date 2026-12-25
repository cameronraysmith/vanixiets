# GreptimeDB under another version number of the same length: the same program
# with the number in its text rewritten, so that a test of a change of version
# compiles no older release. /status reports the number; `select version()` does
# not, its number is not kept as text. null off Linux, where nothing runs it.
{
  lib,
  stdenv,
  runCommand,
  greptimedb,
}:
let
  version = lib.stringAsChars (c: if c == "." then c else "0") greptimedb.version;
in
if stdenv.hostPlatform.isLinux then
  runCommand "greptimedb-${version}"
    {
      inherit version;
      disallowedReferences = [ greptimedb ];
    }
    ''
      mkdir -p $out/bin
      LC_ALL=C sed 's/${lib.escapeRegex greptimedb.version}/${version}/g' ${greptimedb}/bin/greptime > $out/bin/greptime
      chmod +x $out/bin/greptime
      [ "$(stat -c %s $out/bin/greptime)" = "$(stat -c %s ${greptimedb}/bin/greptime)" ]
    ''
else
  null
