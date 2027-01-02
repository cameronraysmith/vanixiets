# The token with which programs of crs58 start computations at Modal, which
# charges for them. Modal's client reads it from the file that
# MODAL_CONFIG_PATH names; no account has this variable set, so a program that
# is not started with it finds no token.
#
# A person creates the token at Modal and types both parts at hidden prompts of
# `clan vars generate stibnite --generator modal-token`.
{
  flake.modules.darwin."machines/darwin/stibnite" =
    { config, ... }:
    let
      prompt = label: description: {
        inherit description;
        type = "hidden";
        persist = true;
        display = {
          group = "modal";
          inherit label;
        };
      };
    in
    {
      vanixiets.secrets.modal-token = {
        prompts.id = prompt "token id" "First part of the token from Modal, which begins with ak-";
        prompts.secret = prompt "token secret" "Second part of the token from Modal, which begins with as-";
        files.id.deploy = false;
        files.secret.deploy = false;
        files.config = {
          owner = config.system.primaryUser;
          mode = "0400";
        };
        # The values are in no argument, and a message never repeats them.
        script = ''
          id=$(< "$prompts/id")
          secret=$(< "$prompts/secret")
          if ! [[ $id =~ ^ak-[A-Za-z0-9]+$ ]]; then
            echo "modal-token: the token id has to begin with ak-, followed only by letters and digits" >&2
            exit 1
          fi
          if ! [[ $secret =~ ^as-[A-Za-z0-9]+$ ]]; then
            echo "modal-token: the token secret has to begin with as-, followed only by letters and digits" >&2
            exit 1
          fi
          printf '[stibnite]\ntoken_id = "%s"\ntoken_secret = "%s"\nactive = true\n' "$id" "$secret" > "$out/config"
        '';
      };
    };

  flake.secretRotation.secrets."vars:modal-token" = {
    origin = "issued";
    place = "modal";
    procedure = "reissue-prompt";
    class = "third-party-key";
  };
}
