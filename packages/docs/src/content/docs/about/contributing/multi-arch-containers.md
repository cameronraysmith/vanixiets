---
title: Multi-Arch Container Builds
sidebar:
  order: 10
---

This configuration builds multi-architecture (x86_64-linux and aarch64-linux) container images using nix2container with pkgsCross for cross-compilation.

## Architecture

The container build system uses a modern Nix-native approach that eliminates the need for QEMU emulation or Docker-based manifest creation.

**nix2container** builds container images as JSON manifests with pre-computed layer digests instead of traditional tarballs.
Images can therefore be pushed directly to registries via the nix: transport, without first being loaded into a Docker daemon.

**pkgsCross** provides cross-compilation at native speed.
An x86_64 host can build aarch64 binaries through cross-compilation rather than emulation, making multi-architecture builds practical on standard CI runners.

**skopeo** with nix: transport pushes images directly from the Nix store to container registries without creating intermediate tarballs or loading into Docker.

**crane** creates multi-architecture manifest lists by referencing already-pushed per-architecture images, then applies additional tags through server-side operations that avoid re-uploading image data.

The containerMatrix flake output provides structured data for CI to discover which containers and architectures to build without hardcoding matrix values in workflow files.

## Platform behavior

The system adapts to the host platform:

On x86_64-linux hosts, x86_64 containers build natively while aarch64 containers are cross-compiled.
On aarch64-linux hosts, aarch64 containers build natively while x86_64 containers are cross-compiled.
On aarch64-darwin hosts, both architectures build on the fleet's x86_64-linux remote builders (see Darwin hosts below).

CI uses ubuntu-latest (x86_64) runners and builds both architectures through a combination of native and cross-compilation.

## Building containers locally

Each container is a flake output, so `nix build` and `nix run` build, load and push it directly.

### Building containers

Build specific container and architecture combinations:

```bash
nix build '.#fdContainer-x86_64'
nix build '.#fdContainer-aarch64'
nix build '.#rgContainer-x86_64'
nix build '.#rgContainer-aarch64'
```

The naming pattern is `{containerName}Container-{architecture}` where architecture is either x86_64 or aarch64.

Build both architectures of a container into `result-x86_64` and `result-aarch64` symlinks:

```bash
nix build '.#fdContainer-x86_64' -o result-x86_64
nix build '.#fdContainer-aarch64' -o result-aarch64
```

Read the architecture and layer count from a built image's JSON manifest:

```bash
jq -r '.arch' result-aarch64
jq '.layers | length' result-aarch64
```

Load a container into your Docker daemon:

```bash
nix run '.#fdContainer-aarch64.copyToDockerDaemon'
docker run --rm fd:latest --help
```

Because nix2container produces JSON manifests, not tarballs, `docker load < result` does not work with this system.

### Pushing manifests

Push multi-architecture manifest lists to the registry:

```bash
VERSION=1.0.0 nix run --impure '.#fdManifest'
VERSION=1.0.0 TAGS="latest,stable" nix run --impure '.#fdManifest'
```

The --impure flag is required because the manifest builder reads environment variables at evaluation time.

Push single-architecture manifests:

```bash
VERSION=1.0.0 nix run --impure '.#fdManifest-x86_64'
VERSION=1.0.0 nix run --impure '.#fdManifest-aarch64'
```

### Inspecting the matrix

View the containerMatrix structure that CI uses:

```bash
nix eval .#containerMatrix --json | jq .
```

This shows the build matrix (container × target combinations) and manifest list (container names).

## Adding new containers

Container definitions live in `~/projects/nix-workspace/vanixiets/modules/containers/default.nix` within the `containerDefs` attrset.

Add a new container by extending the containerDefs attrset:

```nix
containerDefs = {
  fd = {
    name = "fd";
    packages = [ "fd" ];
    entrypoint = "fd";
  };
  rg = {
    name = "rg";
    packages = [ "ripgrep" ];
    entrypoint = "rg";
  };
  # Add your container here
  mytool = {
    name = "mytool";
    packages = [ "mytool" ];
    entrypoint = "mytool";
  };
};
```

The schema for each definition:

- `name`: Container image name (used in tags and manifest lists)
- `packages`: List of nixpkgs attribute names to include in the container
- `entrypoint`: Binary name to use as the container entrypoint (defaults to name if omitted)
- `targets`: Optional list of target architectures (defaults to `["x86_64" "aarch64"]`)

When the package attribute name differs from the binary name, only the entrypoint parameter needs adjustment.
The rg container demonstrates this pattern: the package is ripgrep but the binary is rg.

After adding a container definition, the module automatically generates:

- `mytoolContainer-x86_64` and `mytoolContainer-aarch64` build outputs
- `mytoolManifest` for pushing multi-arch manifest lists
- `mytoolManifest-x86_64` and `mytoolManifest-aarch64` for single-arch manifests
- Entries in the containerMatrix for CI discovery

Test your new container:

```bash
nix run '.#mytoolContainer-aarch64.copyToDockerDaemon'
docker run --rm mytool:latest --help
```

## CI/CD integration

The `.github/workflows/containers.yaml` workflow provides automated multi-architecture container builds and optional registry publishing.

### Workflow structure

The workflow consists of three jobs that run sequentially:

**discover** evaluates `nix eval .#containerMatrix` to generate dynamic job matrices without hardcoding container names or architectures in the workflow file.

**build** runs a matrix job for each container × target combination (fd × x86_64, fd × aarch64, rg × x86_64, rg × aarch64, etc) using a single ubuntu-latest runner with pkgsCross for cross-compilation.

**manifest** runs a matrix job for each container to push multi-architecture manifest lists, but only when the push input is true.

### Workflow inputs

- `version`: Primary version tag (default: "latest")
- `tags`: Comma-separated additional tags applied via crane without re-uploading (default: "")
- `push`: Whether to push images to registry (default: false for workflow_dispatch, true for workflow_call)

### Running the workflow

Trigger manually through GitHub Actions UI with workflow_dispatch, or call from another workflow with workflow_call.

For manual testing, leave push disabled to verify builds without publishing.
For releases, enable push and set appropriate version and tags.

### Adding containers to CI

The CI workflow automatically discovers containers from containerMatrix, so adding a new container definition in modules/containers/default.nix is sufficient.
No workflow file changes are needed.

## Darwin hosts

On aarch64-darwin, the container outputs are the x86_64-linux definitions, exposed under `legacyPackages.aarch64-darwin`.
The x86_64 image builds natively for x86_64-linux and the aarch64 image cross-compiles through `pkgsCross.aarch64-multiplatform`, so every image derivation has `system = "x86_64-linux"`.
Nix dispatches those derivations to the fleet's x86_64-linux remote builders, magnetite and pyrite, which the `nix-builders` clan service configures as `grpc://` stores; most of their inputs substitute from the binary cache.
Defining the images from darwin's own package set would instead produce a darwin-hosted cross toolchain that no Linux builder can build.

The manifest apps (`fdManifest`, `rgManifest`, and their single-arch variants) and each image's `copyToDockerDaemon`, `copyToRegistry`, `copyToPodman`, and `copyTo` apps are darwin derivations, so skopeo and crane run natively while pushing the Linux-built images.

Linux hosts, including CI runners, build containers directly with pkgsCross and need no remote builder.

### Running images locally with Colima or OrbStack

The arm64 image runs natively in the Colima or OrbStack Linux VM on Apple Silicon.
For running and managing OCI containers, see the Colima configuration documented in [container runtime setup](/about/contributing/container-runtime-setup/).

```bash
# Build on the remote builders
nix build '.#fdContainer-aarch64'

# Load into the local Docker runtime
nix run '.#fdContainer-aarch64.copyToDockerDaemon'
docker run --rm fd:latest --help
```

## Implementation details

### Container image structure

Each container includes:

- Base layer: bash and coreutils (shared across containers, cached effectively)
- Application layer: the specified packages from nixpkgs
- Minimal environment: only the listed packages plus essential utilities

The two-layer strategy optimizes for registry caching since the base layer rarely changes while application layers vary per container.

### Cross-compilation strategy

The pkgsCross mechanism selects the appropriate cross-compilation toolchain:

- `pkgsCross.gnu64` for x86_64-linux targets
- `pkgsCross.aarch64-multiplatform` for aarch64-linux targets

When the host system matches the target system, Nix automatically optimizes to native compilation instead of cross-compilation.

### Manifest list creation

Multi-architecture manifest lists are created through a two-phase process:

1. skopeo pushes per-architecture images with arch-suffixed tags (1.0.0-amd64, 1.0.0-arm64)
2. crane creates a manifest list referencing the pushed images by digest and tags it with the version (1.0.0)

Additional tags are applied via crane's tag command which performs server-side operations without re-uploading image data.

Single-architecture builds skip the manifest list creation and push directly to the primary tag.

### Registry configuration

The manifest builder in `modules/lib/mk-multi-arch-manifest.nix` accepts registry configuration:

```nix
registry = {
  name = "ghcr.io";
  repo = "cameronraysmith/vanixiets/${containerName}";
  username = getEnvOr "GITHUB_ACTOR" "cameronraysmith";
  password = "$GITHUB_TOKEN";
};
```

Environment variables can be read at build time using the getEnvOr helper, which requires --impure when invoking nix run.

### Version and tag handling

The version parameter becomes the primary tag and must be set explicitly.
The tags parameter accepts comma-separated additional tags.
If tags is empty and branch is "main", the system automatically adds "latest".

Tag application order:

1. Version tag (1.0.0)
2. Explicit tags from TAGS environment variable
3. Auto-generated "latest" tag on main branch (when no explicit tags provided)

Each additional tag is applied via crane's server-side tag operation referencing the version tag's manifest list.
