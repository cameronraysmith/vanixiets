{ config, ... }:
{
  flake.users.janettesmith = {
    aggregates = config.flake.lib.defaultAggregates;
    meta = {
      fullname = "Janette Smith";
      email = "janette.a.smith@gmail.com";
      gitEmail = "125711642+janetteasmith@users.noreply.github.com";
      githubUser = "janetteasmith";
      sopsAgeKeyId = null;
      loginKeys = {
        previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIePSVx5J/JJ5eN4PSryuL7iP8WXow/SsZOIr96qnKP0";
        current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCrqWVM1V8Q1/3xWh24l7eduLkc57OKyvQL0ilOyzB95PeE7jMaYhFhML5k0b8fvbBxRS4Mw2b5D8iVHaQ55WlqhRHPyf714Xw+clgkFaqUwayg7mYKiynwZ24hCh0Cn7lfpcYZopmrfHVSQrheYWiCT2KR07/N6HIFGxC+aJOE41XPCpt+gSlXlTHZpvdfhfIoVdvdjAVm4AzrZIiCun13+R26QgZuf5rJpskdBKk2cYKb4ccZvH9G1cz6Q4hlsL5HOyScmRnxPCeLAnyEFWc4edzt4C9z0apKscbauWMJ06yVQ7VTACdBrdfYueE1eRLgFNnuFjqH5mKD57dh9zrdKkTuSF3VzCP+HuJoi/LmLWsfzLhxki5PmNBDINrKr3vArtuO2iz7HnhI28OqZaIUU1Iyg8TjvqMCzg7yHQZJCOzu3O5H2Xw7a+cfpDCAXLbk63fVPs7yFJahnskNgn4F0GPH+kJSP76X+6m44TiSf31dbOiCraDkIcHxQEds1IcDzBYy9jXp9rlaRQ2kX5OudraikpyekToCFhY55sak0hVw4ecy+apomQBf8wQqGQXXuEPJlC6MCD4InGXIE8EwC34ebwlfUr8LeKDxT+ksy3fw+pbGBoU+7P+UGeNvHvrHXUYxyMHj058/HIhW6d7pthdXvZJDSdZWVR5JU8s1uQ== janettesmith login 20261218";
      };
      retiredSigningKeys = [
        {
          key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIePSVx5J/JJ5eN4PSryuL7iP8WXow/SsZOIr96qnKP0";
          validBefore = "20261114195233Z";
        }
      ];
    };
  };
}
