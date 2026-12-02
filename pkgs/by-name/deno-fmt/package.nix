# deno's own `dx` would shadow dioxus-cli's wherever both are on PATH.
{ deno, runCommand }:
runCommand "deno-fmt"
  {
    meta = {
      description = "deno alone, without its dx launcher, for `deno fmt`";
      mainProgram = "deno";
      inherit (deno.meta) license platforms;
    };
  }
  ''
    mkdir -p $out/bin
    ln -s ${deno}/bin/deno $out/bin/deno
  ''
