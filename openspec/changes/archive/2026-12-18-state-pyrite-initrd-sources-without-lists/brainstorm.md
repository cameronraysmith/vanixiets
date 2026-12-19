# Brainstorm: state-pyrite-initrd-sources-without-lists

Three scenarios of `apple-laptop-hardware-support` explain why pyrite's initrd
module list comes only from its own profile and stock nixpkgs. Two named the
module `initrd-networking`, imported by the cloud provider aspects, and one
quoted cinnabar's evaluated `boot.initrd.kernelModules`. The module was
removed with the rented hosts' initrd SSH server, which also took `af_packet`
and `virtio_net` out of cinnabar's list.

Options considered:
- Replace the quoted list by the new one. The next change to a cloud host's
  initrd would make it false again.
- State what must hold: the fleet's contributions reach only hosts with a
  cloud provider aspect, cinnabar's list contains the stock `dm_mod` and
  `zfs`, and no module pyrite imports enables initrd networking. These
  survive a change to the module list.

Chosen: the second. The requirements themselves are unchanged.
