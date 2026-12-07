{ lib, ... }:
{
  # Each recipient is sops/machines/<host>/key.json; the private half is
  # sops/secrets/<host>-age.key, installed as /var/lib/sops-nix/key.txt.
  flake.secretRotation.readerKeys = {
    argentum = {
      recipient = "age10yhfnyhs4u8t35wruqm6ts7vu4g30489mzt6vtrt95qk6xxkvsfs9f8tew";
      type = "x25519";
      custody = [ "file" ];
      holder = "argentum";
      roles = [ "machine" ];
    };
    cinnabar = {
      recipient = "age1j3wqa539kjrdtthzm8qep0f2llsycs5wz8g0v7596jrkj60qjdnq4acjaj";
      type = "x25519";
      custody = [ "file" ];
      holder = "cinnabar";
      roles = [ "machine" ];
    };
    electrum = {
      recipient = "age195r8vrsxqxmljgmxf3reeqyxzj2lh6mldxep8uf7npjs2f2e7q7shxlsfp";
      type = "x25519";
      custody = [ "file" ];
      holder = "electrum";
      roles = [ "machine" ];
    };
    galena = {
      recipient = "age1jlzegwjhm0kkk5l9qm4s8m0z4fcxvngwlfpzxsjfhq0h8yschehsf72cg7";
      type = "x25519";
      custody = [ "file" ];
      holder = "galena";
      roles = [ "machine" ];
    };
    magnetite = {
      recipient = "age1a7a70qcpjemlvk6q4uaf4k77p9eq7lj7wcal5jdj3xuetznyqdrs3mfnsf";
      type = "x25519";
      custody = [ "file" ];
      holder = "magnetite";
      roles = [ "machine" ];
    };
    pyrite = {
      recipient = "age1eajmgz9zvq639zjnmqcaklst6u3s7un8k68nd4klnnlswgtrnylq7twk4v";
      type = "x25519";
      custody = [ "file" ];
      holder = "pyrite";
      roles = [ "machine" ];
    };
    rosegold = {
      recipient = "age1a5wlgkx7q0xrhs20eye8fz6cg6famvcljmy3dwf7ztn94zn6k4fsuu3fcg";
      type = "x25519";
      custody = [ "file" ];
      holder = "rosegold";
      roles = [ "machine" ];
    };
    scheelite = {
      recipient = "age19udvgudt36yapax0uup3yc6qsqsa62x59sg689jlpp8uhsdv89mq90z3ta";
      type = "x25519";
      custody = [ "file" ];
      holder = "scheelite";
      roles = [ "machine" ];
    };
    stibnite = {
      recipient = "age1uauytegqg9nn2w72s4te8l5n9azyngvwwyehhklcysd0ehaseaxqcxj08e";
      type = "x25519";
      custody = [ "file" ];
      holder = "stibnite";
      roles = [ "machine" ];
    };
  };

  flake.secretRotation.secrets = lib.listToAttrs (
    map
      (host: {
        name = "sops:${host}-age.key";
        value = {
          origin = "generated";
          place = "clan";
          procedure = "rekey-reader";
          class = "recipient-key";
          unlocks = [ host ];
        };
      })
      [
        "argentum"
        "cinnabar"
        "electrum"
        "galena"
        "magnetite"
        "pyrite"
        "rosegold"
        "scheelite"
        "stibnite"
      ]
  );
}
