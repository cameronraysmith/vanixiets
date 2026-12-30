## 1. The service

- [ ] 1.1 Write `modules/clan/services/headscale/` (roles `server` and `peer`, README with the trust boundary) and its instance `modules/clan/inventory/services/headscale.nix` (D2–D9, D12–D14). — verify: the machine checks of cinnabar, magnetite, pyrite, stibnite, argentum and rosegold evaluate; cinnabar's evaluated headscale listens on `49.13.68.78:443`, and only `ntfy` and `matrix` have the admitted services' address among their listeners.
- [ ] 1.2 Declare headscale's two public ports for cinnabar in `modules/lib/topology-facts.nix` and regenerate the topology pages. — verify: `checks.x86_64-linux.topology-ports` and `fleet-topology-fresh` pass.
- [ ] 1.3 Add `vmTests.x86_64-linux.headscale` (D10) with its size class and its entry in `modules/checks/vm-test-evaluates.nix`. — verify: it passes on pyrite, with the driver's `test script finished in` recorded in `modules/vm-tests/README.md`.
- [ ] 1.4 Add the daily check of the control server's certificate on cinnabar, listed in cinnabar's `notifiedUnits`. — verify: in the runtime test it passes on the served certificate and fails when that certificate has fewer than 14 days left.

## 2. Before the port opens

- [ ] 2.1 **[operator]** The deployer's key is withdrawn and its files under `/var/lib/fleet-deployer/keys` on cinnabar are deleted. — verify: the directory holds no file.
- [ ] 2.2 **[operator]** Publish the `A` record of `headscale.scientistexperience.net` with `nix run .#terraform`. — verify: `dig A headscale.scientistexperience.net` answers `49.13.68.78`, and `dig AAAA` answers nothing.
- [ ] 2.3 **[operator]** Sign the release with the service. — verify: cinnabar, magnetite and pyrite run it, and every fleet alert posted since is read and has its cause recorded.

## 3. After the deploy

- [ ] 3.1 Read cinnabar from outside. — verify: `curl -sI https://headscale.scientistexperience.net/health` answers 200 with a publicly trusted certificate; of cinnabar's public ports only TCP 22, 443, 655 and UDP 655, 3478 answer; root's authorized keys on every server hold no line of `fleet-deployer@cinnabar`.
- [ ] 3.2 **[operator]** Join and register cinnabar, magnetite, pyrite and the Macs, each with `sudo tailnet-join` on the host and the line it prints on cinnabar. — verify: `headscale nodes list` shows each with its tags and no expiry; on each host the route to cinnabar's overlay address names `tinc-vanixiets` or `utun10`.
- [ ] 3.3 Read each Mac. — verify: from cinnabar an echo request and TCP 22 at its tailnet address get no answer, and tincr holds `utun10`.
- [ ] 3.4 **[operator]** Register the first phone and set it up: caddy's root certificate, the Tailscale app with the control server's address, "Allow incoming connections" off. — verify: on a mobile network, `https://ntfy.sciexp.internal` and `https://matrix.sciexp.internal` open, `https://omnigraph.vanixiets.internal` does not resolve, and a test alert arrives; then the phone goes back to tincapp, where the same names open.
- [ ] 3.5 Cause the faults of D15. — verify: each command with its output in `verify.md`.
- [ ] 3.6 Correct the runbook `packages/docs/src/content/docs/development/operations/tailnet.md` where registering the hosts and the phone differed from it. — verify: `just docs check` passes.

## 4. Integration Verification

- [ ] 4.1 Verify both networks end to end with ZeroTier gone: every overlay member and service over tincr from pyrite and stibnite, every registered host in `tailscale status`, and ntfy and Matrix from the phone. — verify: the reachability matrix with the interface each connection used, in `verify.md`.
- [ ] 4.2 **[gate]** This change archives only after `migrate-mesh-to-tincr`, whose A128 and overlay designations it relies on; renumber A718–A729 if taken. — verify: `openspec validate add-headscale-for-tailscale-clients --strict` passes against the corpus after `migrate-mesh-to-tincr` has archived.
