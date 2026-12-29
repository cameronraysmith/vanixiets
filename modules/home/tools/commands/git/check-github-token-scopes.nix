{ ... }:
{
  flake.modules.homeManager.tools =
    { pkgs, ... }:
    {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "check-github-token-scopes";
          runtimeInputs = with pkgs; [
            curl
            gh
            gnugrep
          ];
          text = ''
            case "''${1:-}" in
              -h|--help)
                cat <<'HELP'
            Check GitHub personal access token scopes

            Usage: check-github-token-scopes < FILE
                   check-github-token-scopes

            Lists the active scopes of the GitHub token on standard input. At a
            terminal, with nothing on standard input, it asks `gh auth token` for
            the one you are logged in with. A fine-grained token has no scopes.

            It takes no token as an argument, since every account on the machine
            can read the arguments of a running program.
            HELP
                exit 0
                ;;
            esac
            if [ $# -gt 0 ]; then
              echo "Error: a token goes on standard input, never in an argument." >&2
              echo "Try 'check-github-token-scopes --help' for more information." >&2
              exit 1
            fi

            if [ -t 0 ]; then
              echo "Checking the token of 'gh auth token'." >&2
              token=$(gh auth token)
            else
              IFS= read -r token || true
            fi
            if [ -z "$token" ]; then
              echo "Error: no GitHub token on standard input" >&2
              exit 1
            fi

            headers=$(printf 'header = "Authorization: token %s"\n' "$token" |
              curl -sS -f -I --config - https://api.github.com)
            grep -i '^x-oauth-scopes' <<<"$headers" ||
              { echo "Error: GitHub names no scopes for this token" >&2; exit 1; }
          '';
          meta.description = "Check GitHub personal access token scopes";
        })
      ];
    };
}
