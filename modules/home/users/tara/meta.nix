{ config, ... }:
{
  flake.users.tara = {
    aggregates = config.flake.lib.defaultAggregates;
    meta = {
      fullname = "Tara Chari";
      email = "17519396+tarachari3@users.noreply.github.com";
      githubUser = "tarachari3";
      sopsAgeKeyId = "tara";
      loginKeys = {
        previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHwVoxa3ZO+DA+Tun3vthf2oiY2itTqSA5t9lm5Ac8vg";
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCkYiqlBkfe4nqDf0Tmh1h/oEu8lhvKfZZvVdQQtdSPkGtNikf+HoTwJO0UTmszZGSt+fej9/E+yABvVhCFBAKEdOQk2AOKEOr3VBBNgStCHvoGIbsTI5J+Vh1IueN09Yko+87DhB0Z4nJaJF1j+g84AguJWG4ihb3SiDDEMuRH7wZpKXUpMhsubpLVpm1huzYC09Yuxzzv1P70HpmE16+qbt1lPIrWRGgMPJPsCRY2QEsHaIEvStDpd0k6BGgS3Zwj/U2Do8Cu38V8DPK2ZmP6N3n8LU9GljVFrteUj9YbR5xUKKXunqkiOZIDY1r9GfErMKrCGonXCwUT9Et/pRwLgaBgJKG/jbqD11QhabGkgenE5W2Gt9y7DJwLgmU4hYb4UjJy+zB/psphWFhQ8y8dUEHxD0voTjDHYhAKMSRf2AOxXD+yX6Oai/vnxJSdGXeB+YH03Eysg4c/o+6/+DwFMqAWBam5WmAXsudjmsFib0sdzBhLW5CFkUxK1cuneXAkwLPvRDhTg5Ql4rbz8VL5m3xIXxdN54H6tBoxu+fqX8oKZykcW1rhTLfbv8QeNb+zeHdcliVTvel5b1A2PIOUZ6s7+TojxVi3pqaA7LcfP2mHz5WTXH2YxqgBHtBuh7A1PS1a/Y0vJdXzTcui4LGY4743S2bsn5VlQYDZXyd8MQ== tara login 20261218";
      };
      retiredSigningKeys = [
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHwVoxa3ZO+DA+Tun3vthf2oiY2itTqSA5t9lm5Ac8vg";
          validBefore = "20261114195233Z";
        }
      ];
    };
  };
}
