# Cutover record: ZeroTier to tincr

This file collects the evidence the operator reads at task 10.1 and holds the decision.
Each section names the task that fills it; a section reading "pending" has no evidence yet, and the task stays open until it does.
Each entry gives its host, its date and the command that produced it, so it can be rerun; the raw captures were kept only on stibnite at the time.

## Reachability (9.4, 9.10)

Pending: the matrix from pyrite, one Mac and pixel11, the forwarding check and cinnabar's bounded outage window.

Recorded so far, not the matrix:

- stibnite and rosegold (2026-12-11 04:57Z, latest activations, no manual touch): `scutil --dns` shows "Request AAAA records" for `vanixiets.internal` and "Request A records, Request AAAA records" for `zt`; `curl -sk -o /dev/null -w '%{http_code}' https://matrix.vanixiets.internal/_matrix/client/versions` prints `200` (9.10).
- argentum: offline at that read; see 9.3's note on its brief wakes.
- pyrite, stibnite and rosegold sit behind one home router, and each listens on port 655, so cinnabar and magnetite see all three at the same translated UDP address; stibnite holds that mapping and reaches both servers over UDP, while pyrite's links to cinnabar and magnetite carry data over TCP (finding F37, tasks.md 9.3). Whether that needs a fix is a question for the decision below.

## NAT traversal (9.5)

Pending: `tinc -n vanixiets info <other>` from pyrite and one Mac behind different real routers, with the routers' port behaviour.

## Deploys (9.6, 9.11)

Pending for 9.6: the per-host deploy logs over `<host>.vanixiets.internal`.

Recorded for 9.11, `clan machines update <mac>` with no `--target-host`:

- rosegold (2026-11-19, `main` at `f85cbc6a`): clan reached `rosegold.vanixiets.internal` at `fd09:836d:82f8:3d7d:1223:1753:c29:debe` over the vanixiets network, copied the closure to `ssh-ng://cameron@rosegold.vanixiets.internal:22` and returned 0.
- argentum (2026-11-19 04:23Z, `main` at `f130d8ed`): clan reported "Machine argentum reachable via vanixiets network", copied the closure to `ssh-ng://cameron@argentum.vanixiets.internal:22` and switched to it; argentum then ran generation 30 with tincr running.

## A65 (9.7)

Run 2026-12-11 04:58Z from stibnite, with server verification off (`-k`) and no client certificate, a POST to `https://magnetite.vanixiets.internal:4318/v1/metrics`:

- store curl (curl 8.23.0, OpenSSL 3.5.9): refused at the handshake, `tlsv13 alert certificate required`;
- `/usr/bin/curl` (LibreSSL 3.3.6): refused at the handshake, reason 1116, the same alert.

Without `-k` both stop earlier at their own check of the server's certificate, which tests the client rather than A65.

## Break-glass (7.1, 7.2, 9.8)

Pending: each host class with its path and evidence.

## Decision (10.1)

Pending: approve or reject, with date, soak length and conditions.
On reject, groups 11 and 12 are not run and design D18 applies.
