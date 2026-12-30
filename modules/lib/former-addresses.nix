# Addresses the committed certificates still name, from a network no host is on.
# A certificate's names are its generator's validation, so dropping one issues
# it anew, which needs its authority's private key. Remove this file, its
# readers and the `.zt` names beside them when the certificates of
# nix-builders and otel-collector are next issued.
{
  flake.lib.formerAddresses = {
    argentum = "fddb:4344:343b:14b9:399:93f7:54d5:ad7e";
    magnetite = "fddb:4344:343b:14b9:399:930f:39db:40d2";
    pyrite = "fddb:4344:343b:14b9:399:937e:8067:8028";
    rosegold = "fddb:4344:343b:14b9:399:9315:3431:ee8";
    stibnite = "fddb:4344:343b:14b9:399:9324:19d9:3451";
  };
}
