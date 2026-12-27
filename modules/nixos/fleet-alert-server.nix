# How this fleet runs the fleet alert evaluator, flake.modules.nixos.fleet-alert.
# That module stays free of `vanixiets.secrets` so the runtime tests can import it
# with their own credentials. Here its ntfy token and its store password come from
# the ntfy-alerter and greptimedb-users entries, read through
# config.vanixiets.secrets. This aspect does not import the aspects that declare
# those entries, so a host that imports this one without them fails evaluation
# naming the missing secret.
{
  flake.modules.nixos.fleet-alert-server =
    { config, ... }:
    {
      # Fleet alert evaluator (ADR-009; design D3, D12): queries `fleet` as
      # the regulator account and posts to fleet-alerts with the shared
      # alerter token, which the failure notifier's template and resolve
      # hooks use too. The host holds only the token side of ntfy-alerter;
      # cinnabar holds the server's ntfy-alerter-env.
      services.fleet-alert.evaluator = {
        enable = true;
        tokenFile = config.vanixiets.secrets.ntfy-alerter.files.token.path;
        regulatorPasswordFile = config.vanixiets.secrets.greptimedb-users.files.regulator-password.path;
      };
    };
}
