# Pyrite's out-of-tree kernel modules

`snd-hda-macbookpro.nix` builds the Apple CS8409 speaker initialization from davidjo/snd_hda_macbookpro against the kernel's own `sound/hda`.
`hci-uart-macbook.nix` builds the kernel's own `hci_uart` without the six-line BCM power-transition wake call.
Both build on any kernel nixpkgs selects.
Neither reaches pyrite until its source gate passes.
The two patches here change code of Linux and of davidjo/snd_hda_macbookpro, so they are under the GPL 2.0 only, in [LICENSE-GPL-2.0.txt](LICENSE-GPL-2.0.txt).

## Kernel source check

Each module's `<module>.sources.json` records the kernel it was last revalidated on and four sections:

- `files`: sha256 of each kernel file kbuild recorded as a dependency of the module's objects, within the module's prefixes.
  - For the audio module, that means `cs8409.o` and `cs8409-tables.o` under `sound/` and `include/sound/`.
  - For the Bluetooth module, that means `hci_bcm.o`, the patched object, under `drivers/bluetooth/`.
- `watched`: kernel files the module depends on without compiling or including them.
  - For the audio module, `generic.c`, `codec.c` and `jack.c`, whose static routines davidjo copies.
  - For the Bluetooth module, the `Makefile` that selects the objects.
- `config`: the value of each option tested by a file the module's objects compile or include within its prefixes, its own headers among them, plus the options that select the module, `CONFIG_MODULE_SIG` and `CONFIG_MODVERSIONS`.
- `symbols`: the export type and namespace of each symbol the module imports.

`kernel-source-gate.nix` computes the same manifest from `kernel.src`, `kernel.dev` and the module build, and fails naming every entry that differs.
It also fails when a recorded file differs between `kernel.src` and `kernel.dev`'s source tree, when a recorded audio header is missing from `kernel.dev`'s source tree, or when an imported symbol is not exported.
Both modules compile their own directory (`sound/hda/`, `drivers/bluetooth/`) from `kernel.src`, while the kernel itself is built from nixpkgs' patched source, so the gate also fails, naming the patch and the file, when a patch the kernel derivation applies touches that directory.
Evaluation succeeds on every kernel.
When the gate fails, `pyrite-audio`, `pyrite-bluetooth`, `pyrite-wifi` and `nixos-pyrite` fail at build time, and the failure names what changed.

## When the source check fails

For each changed entry, read the kernel's change and decide whether the module still holds:

- **A changed `files` entry:**
  - Read the stable commits that touch it (`git log <old>..<new> -- <file>` in the stable tree).
  - For the audio module, check whether davidjo's code depends on what changed: struct members it reads, jack-table or control lifetimes, locking rules.
  - For `hci_bcm.c`, check that the omitted wake call and its cleanup are still the code `hci-uart-macbook.patch` removes.
- **A changed `watched` file:** compare the change with the copy of that routine in `patch_cirrus/cirrus_apple.h` or `patch_cirrus_hda_generic_copy.h`. For the Bluetooth `Makefile`, check that `hci_uart` still links the same seven objects.
- **A changed `config` value:** check that the module still builds the same code paths. A selecting option set to `n` means the module is no longer the one pyrite needs.
- **A changed `symbols` entry:** read the function's new contract. A namespace change also needs `MODULE_IMPORT_NS` in the module.
- **A file new to `files`:** the module now includes another kernel file. Read it as a changed file.

If the module still holds, re-record.
The command builds the manifests on an `x86_64-linux` builder and writes both JSON files:

```
nix run .#record-kernel-module-sources
```

Commit the JSON with the change that moved the kernel.
The failure of a module build itself (a compile error, or the Bluetooth patch no longer applying at `--fuzz=0` or failing its six-line check) comes before the gate can name anything.
The build then prints a line pointing here, and the same comparisons apply.
If the module does not hold, fix the module or its patch first, then re-record.

The gate compares sources, configuration and symbols only.
It does not see behaviour changes in kernel code the modules call but neither compile nor include: in `sound/core`, `sound/hda/common` or `net/bluetooth`, for example.
Nor does it see headers the modules include from outside the recorded prefixes, such as `include/linux` and, for `hci_uart`, `include/net/bluetooth`: a changed prototype there is compiled against the new header, so what can slip through is a change of meaning.
A behaviour change selected by a kernel option outside the recorded options passes the same way.
Only the checks on pyrite below catch those.

## After deploying a new kernel to pyrite

After reboot:

- `uname -r` shows the kernel the build targets, the one in pyrite's toplevel; the record's `kernel` field names the last revalidated kernel and is not compared.
- `modinfo -F filename snd_hda_codec_cs8409 hci_uart` shows both modules under `/run/booted-system/kernel-modules/lib/modules/$(uname -r)/updates/`.
- `speaker-test -c2 -t wav -l1` plays on the speakers. Start at low volume: this driver has no speaker DSP.
- `bluetoothctl show` lists the controller as powered.
- Wi-Fi associates (`nmcli device status`).
