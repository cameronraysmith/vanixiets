{ config, ... }:
{
  flake.users.christophersmith = {
    aggregates = config.flake.lib.defaultAggregates;
    meta = {
      fullname = "Christopher Smith";
      email = "christophersmith@example.com";
      githubUser = null;
      sopsAgeKeyId = null;
      loginKeys = {
        previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKPi1aUkaTAykqzTEQI1lr8qTpPMxXcyxZwilVECIzAM";
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDaKBWj3OmYL6fwBMR/0IVBtXYMJThSMFKj0ZXEGWQeAFfK5Plrk8edtdWP4f4qBUA9bqmBtVIPOZM912QV7DyDi4J4qW2IMtPsIDTDtm9TdD7dO+6pLOagXB1ajjneKidAP5vJbNvuxdzcZYRwzHiUOEBKswzuuxQ92WzF6RKsMaUJIL8Ueh73BRBv/B0mgrX4eI/YxJB/FMpEm3tMrWE3YczOexbPrKrdP97D1IbclSUGzUJKCQcnj5stP6U/rdWH4dBUPJ6GfXQ78r/7sFi4Mwqx1C1i/ZMY6hIbf7yaVGPabOqIzc9KZUEtzbvKVwKTUNLN4cjN1f6yea3WddVjVKpi+4BtJdkS0EYRMeUNhBrABrGa9HlLWTq6NdBDV8SX7IPLR4Yqv8IJ1jAUgPIpBvWUKheAjZhodI0o/NLgCeRqjKx7JmrGOOcO8T/xjy6D/eaxhPabidkcBrfJ3infMOPq4f0Zw79pHHXQ8xe6IjfOMBw4QHAUUTmu+q4lHjGHL04nR3og5YvB8DiHQJA616+SRA7753mG7R3LtqTHF1r+110D5KsqiSfsHN8z5Rr3Nda2kEI2uboAs2j/vVeDMcR7L/O8Lb0LN6PdrTWzdnlwaHFFWAkQTGCDX1UeOAgEbpJueCJ/an545mj4iv/PiDmTeB05RmepzsXpgCo9iQ== christophersmith login 20261218";
      };
      retiredSigningKeys = [
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKPi1aUkaTAykqzTEQI1lr8qTpPMxXcyxZwilVECIzAM";
          validBefore = "20261114195233Z";
        }
      ];
    };
  };
}
