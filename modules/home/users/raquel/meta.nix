{ config, ... }:
{
  flake.users.raquel = {
    aggregates = config.flake.lib.defaultAggregates;
    meta = {
      fullname = "Raquel";
      email = "raquel@example.com";
      githubUser = null;
      sopsAgeKeyId = null;
      loginKeys = {
        previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAIBdSMsU0hZy7MPpnFmS+P7RlN/x6GwMPVp3g7BOUuf";
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC6ELCnuccqU+AUfjd4YMtU+vEjeX3nk04kvGT5alx2zGu2mnOIi+ycU2bRPFkcL0i1q2fCugrmNnxPxJZRAY/9fGaKPgXOxXAtULJl9v5/LZ8m+wNJSxrX9s8fPLmblbUidlM5+oYkc1wgM4UV6RiGbza/WhqyFN3oSH7vl0SY6r2k/BUkKBYfl+pWSif3Or6x1iLfPBqt/Lh/v7WLythB+6Ujsom5pRAo01G9uewS8MW36DYQ8R7v93I5ITrkzq8QllSo3BweO28JJkpMx6R8sbr+QhKnNeMuOSlhmiH60Kb5N1ROVXE2+x8q6UWPHVOxxFep3eddnvdavYaBngWDEvgqNnjis8dnOjImKhcXw76mSKAAZURT50WrX9A8lgyTBHWhXnTelilXn9DeM9uRNXnhG/CCSCeVae/yCcgVOtgOR8qRy7DONxjIRqi1PQcq2Nitcxg4BrTLROitwnNLcbkRVyOI4eXqq4belBjZYweSitw4+AmKay58N6cPVkAqB5529YvPFDq6/UgVoysDHcjK1bRIMjMvKK/kwetZZkJZB7Zog/Y9DmIgf1hPVQGAF30gBE/APOvl8nM2/AvHnhxKJcIvYyT6+WBviaG0fyCCcDsIi+/SZjUSAQhlocVvqZ5ZrGeA1Sq7t/TJXKvZEuxWupG3+VaS+9Ltjcbtgw== raquel login 20261218";
      };
      retiredSigningKeys = [
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAIBdSMsU0hZy7MPpnFmS+P7RlN/x6GwMPVp3g7BOUuf";
          validBefore = "20261114195233Z";
        }
      ];
    };
  };
}
