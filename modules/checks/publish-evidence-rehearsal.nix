# Behavioural check: the publish-evidence program, which otherwise only runs
# as the browser-evidence nixbot effect (`event`: pull_request after every
# succeeded pull request build, build_finished after a failed one; and
# `main` on default-branch pushes) against nixbot, R2 and a pull request.
#
# A python server stands in for nixbot's build API and pr-comment API and
# for R2's S3 API at a path prefix. It stores objects in $TMPDIR, where a row
# may seed a baseline receipt or a pull request marker. It logs every request,
# as JSONL with each S3 request's credential scope and prefix, and as raw
# bytes. The nix-store command is the real one, against a chroot store in
# $TMPDIR holding the report fixtures, which are sandbox inputs and so readable
# at their real store paths.
#
# The report fixtures are synthetic trees in the artifact contract's shape
# (packages/docs/tests/report/README.md), built from the repository's own
# policy.ts matrix. A failed attempt carries, as Playwright's does, a PNG
# screenshot, video.webm, error-context.md and trace.zip.
#
# A control first runs the repository validator on each fixture. The
# publisher's rejections below are then its own, not the validator's, except
# for the invalid-evidence row and the absolute path, which the validator would
# reject too. One fixture renames the failing test to hold a backtick and a
# `|`. The validator admits only policy.ts's names, so the row of that fixture
# runs the real publisher with its validator path pointed at a copy of the
# report tools whose policy.ts holds that name.
#
# Asserted: a passing and an assertion-failing report are published with the
# exact bundle and the schemaVersion 3 receipt. The bundle is run.json,
# completion.json, and every screenshot, video, error context and trace the
# attempts reference. The receipt is a function of the report alone: its
# identity is [attribute, outPath] and <obs> the first 32 hex of that
# identity's compact JSON's SHA-256. So another build of the same report (a
# failed aggregate, a skipped_local attribute) reproduces the receipt byte for
# byte. A repeat run is a no-op and a fresh destination receives identical
# bytes.
#
# Every rejected run exits 1 with its exact message and leaves no receipt or
# staging directory behind. The rejected cases are:
#   - another report's --out;
#   - a missing, unfetchable or unrealisable report;
#   - a failed report outside a failed event build (main mode, or a build
#     nixbot records as succeeded);
#   - traversal, absolute or symlinked attachments (a screenshot, a video);
#   - a screenshot that is not PNG, a video that is not EBML, a trace that is
#     not a ZIP, an error context that is not UTF-8 or holds a NUL;
#   - build/report identity mismatches, a wrong event kind, malformed events
#     and invalid evidence.
#
# Rows rejected from the event
# alone make no API request. An attachment of any other extension (.txt) is
# neither checked, uploaded, listed nor linked.
#
# Upload rows, each with its exact exit status, output lines, S3 requests
# (method, key, Content-Type, status, credential scope and prefix), comments
# and marker: main uploads to ttl-90d/v1/<obs>/ receipt last and never
# comments, and another main build of the same report writes nothing.
#
# A pull request build first probes ttl-90d/v1/ for main's receipt of its
# report with a read-only credential. When the receipt is present, the build is
# unaffected and uploads nothing. When it is absent, the build uploads to
# ttl-30d with a credential confined to ttl-30d/, upserts one marker comment
# and records a `current` marker at ttl-30d/pr/<n>.json. A probe failure names
# its key.
#
# The comment is asserted byte for byte. Its failed-attempt table is collapsed
# in a <details> element under a summary naming each failing test (at most
# three, then how many more) with each browser's failed attempts out of its
# attempts. The table links each attempt's screenshot, video, context and trace
# (the trace through trace.playwright.dev with the URI-encoded Worker URL),
# only for the files published, with the test name sanitised. A recovered
# attempt is still listed, and a report without a failed attempt says
# `No failed attempts.`.
#
# Retries and later builds of one report write no new objects. A reverted pull
# request supersedes its current comment once.
#
# The stub accepts only requests SigV4-signed with a temporary credential
# minted from the parent secret, and enforces the token's scope and prefixPaths
# (negative controls sign their own read-only and ttl-30d credentials). No pull
# request row ever writes into ttl-90d, and no request in any row carries the
# parent secret. Other builds land under ttl-90d without probe or comment; a
# failed PUT names its key and writes no receipt; a corrupted remote receipt
# conflicts; missing R2 variables or NIXBOT_API_URL (main) fail before any
# request.
#
# One run per settled pull request build: `event` takes both pull_request
# and build_finished, and rejects any other kind. A pull_request event of a
# succeeded build publishes as the affected row does.
#
# For a head commit with an identical tree nixbot reuses a terminal build, so
# the event's build rev may differ from pullRequest.headRev. The comment then
# names both ("reused for head ..., same tree"). Every marker records `head`
# (the build rev when the event has no headRev), and a reused build of main's
# report supersedes a current comment.
#
# A failed build that stopped before producing the report (evaluation
# failed with no attributes, or the report attribute failed or
# dependency_failed) declines: `no report (build N: <status>)`, exit 0,
# nothing published. For a pull request with a current comment it posts the
# exact superseded body naming both revs and writes a superseded marker with
# a null obs. Later runs parse that marker, whether they decline, are
# unaffected or are affected, and an affected run replaces it with a current
# one. Without a marker a declined build stays silent.
#
# Rendered views: a report whose passing attempt references view-fleet and
# view-network screenshots at Playwright's hashed attachment paths
# (attachments/view-fleet-<sha1>.png) gets a `Rendered views` section after its
# failed-attempt result, asserted byte for byte. The base is the report
# nixbot built for the base revision, read from ttl-90d with the read-only
# credential only. The rows are:
#   - with a merge base (GitHub's compare API, stubbed) whose report main never
#     published, both base cells say so (pr-views-unpublished-base);
#   - with a merge base whose report a real main run published carrying a
#     view-fleet screenshot only, the fleet row shows the base image and the
#     network row says the base report has none (pr-views-base). That
#     screenshot has another hash, so the match is by view name without the
#     hash;
#   - without a merge base, the newest of main's commits whose report is
#     published is the base (pr-views-main-fallback);
#   - a report without views gets no section and makes no base request
#     (pr-views-none).
{ ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      system,
      ...
    }:
    let
      publishEvidenceProgram = config.apps.publish-evidence.program;
      reportTools = ../../packages/docs/tests/report;

      rev = "0123456789abcdef0123456789abcdef01234567";
      otherRev = "fedcba9876543210fedcba9876543210fedcba98";
      reportAttr = "checks.x86_64-linux.package-vanixiets-docs-test-e2e-report";
      unrealisable = "/nix/store/zyxwvsrqpnmlkjihgfdcba9876543210-vanixiets-docs-e2e-report";
      # The failed attempt's attachments, as Playwright names them.
      attemptDir = "test-results/reader-journey-chromium";
      screenshot = "${attemptDir}/test-failed-1.png";
      video = "${attemptDir}/video.webm";
      errorContext = "${attemptDir}/error-context.md";
      trace = "${attemptDir}/trace.zip";
      # The failing test's name in policy.ts, and the name the sanitised
      # fixture's policy gives it instead.
      testName = "reader finds bootstrap prerequisites and a guided reading path";
      unsafeTestName = "reader `finds` a | b path";

      # Fixture credentials: the parent secret must never reach the stub.
      accountId = "abcdefabcdefabcdefabcdefabcdef01";
      accessKeyId = "a1b2c3d4e5f60718293a4b5c6d7e8f90";
      parentSecret = "0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0"; # gitleaks:allow
      taskToken = "rehearsal-task-token";
      prRev = "1111111111111111111111111111111111111111";
      mainRev = "2222222222222222222222222222222222222222";
      mainRev2 = "3333333333333333333333333333333333333333";
      affectedRev = "4444444444444444444444444444444444444444";
      laterRev = "5555555555555555555555555555555555555555";
      # A main commit whose only build failed with a failed report.
      failedMainRev = "cccccccccccccccccccccccccccccccccccccccc";
      revertedRev = "6666666666666666666666666666666666666666";
      # Pull request heads whose tree an earlier build already built.
      reusedHeadRev = "7777777777777777777777777777777777777777";
      revertedHeadRev = "8888888888888888888888888888888888888888";
      # A main commit whose tree a pull request build already built, so nixbot
      # has no build of the commit itself, and that tree.
      batchRev = "9999999999999999999999999999999999999999";
      batchTree = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
      unbuiltTree = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
      # The fleet-topology spec's Chromium attempt directory, the base
      # revisions of the rendered-views rows (one whose report main never
      # published, one it did), and their heads.
      viewDir = "test-results/fleet-topology-chromium";
      # Playwright copies a path attachment to attachments/<name>-<sha1 of
      # its source path>.<ext>; the base's fleet view has another hash than the
      # head's, as an image attached from another path does.
      headFleet = "${viewDir}/attachments/view-fleet-c40690a8a3f7971c43dfcc429190d1badf632eb2.png";
      headNetwork = "${viewDir}/attachments/view-network-7ac9ed583e28e122e0ba4835dd16551bb332db56.png";
      baseFleet = "${viewDir}/attachments/view-fleet-0123456789abcdef0123456789abcdef01234567.png";
      unpublishedBaseRev = "dddddddddddddddddddddddddddddddddddddddd";
      publishedBaseRev = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
      viewsRev = "abababababababababababababababababababab";
      fallbackRev = "cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd";
      evidenceKeyRoot = "projects/vanixiets/browser-evidence";
      # The Worker URL of evidenceKeyRoot: the key without `projects/`.
      evidenceOrigin = "https://evidence.vanixiets.net/vanixiets/browser-evidence";

      # node fixture.mjs <variant> <out> <policy.ts>: one synthetic report.
      # The reader journey of the first project carries the failed attempt. It
      # is retried to a pass (flaky) in `passing` and `recovered` (the same
      # report under another store path, which main has not published), and
      # final everywhere else it fails. In `cap` instead the first four cases
      # fail in every project. `steady` passes at the first attempt, so it
      # has no attachments. `views` and `base-views` pass as `steady` does,
      # but the passing attempt of one Chromium case (the fleet-topology
      # spec's when policy.ts has it) references view screenshots:
      # view-fleet and view-network at hashed paths, or a view-fleet of
      # another hash only.
      # The failed attempt references a screenshot,
      # video, error context and trace, except in `unknown-extension`, whose
      # attempt references a screenshot, a trace and notes.txt.
      fixture = pkgs.writeText "publish-evidence-report-fixture.mjs" ''
        import { mkdirSync, symlinkSync, writeFileSync } from "node:fs";
        import { dirname, join } from "node:path";

        const [variant, root, policy] = process.argv.slice(2);
        const { requiredCases, requiredEngines } = await import(policy);
        // The publisher checks each attachment's leading bytes, not only its
        // extension: a 1x1 PNG, an EBML header, a ZIP local file header,
        // and UTF-8 text with non-ASCII characters.
        const png = Buffer.from(
          "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
          "base64",
        );
        const webm = Buffer.concat([Buffer.from("1a45dfa3", "hex"), Buffer.from("video fixture")]);
        const zip = Buffer.concat([Buffer.from("504b0304", "hex"), Buffer.from("trace fixture")]);
        const markdown = "# Instructions\n\nTest info: reader journey \u2014 \u00fcn\u00efc\u00f6de\n";
        const system = variant === "darwin" ? "aarch64-darwin" : "x86_64-linux";
        const config = variant === "negative-config" ? "playwright.negative.config.ts" : "playwright.config.ts";
        const projects = config === "playwright.config.ts" ? requiredEngines[system] : ["chromium"];
        const failing = [
          "failing",
          "traversal",
          "absolute",
          "symlink",
          "not-png",
          "not-webm",
          "not-zip",
          "not-utf8",
          "md-nul",
          "symlink-video",
          "unknown-extension",
          "sanitised",
          "cap",
        ].includes(variant);
        const dir = "${attemptDir}";
        const shot =
          { traversal: dir + "/../reader-journey-chromium/test-failed-1.png", absolute: join(root, "${screenshot}") }[
            variant
          ] ?? "${screenshot}";
        const failure =
          variant === "unknown-extension"
            ? [shot, dir + "/notes.txt", "${trace}"]
            : [shot, "${video}", "${errorContext}", "${trace}"];
        const views = { views: ["${headFleet}", "${headNetwork}"], "base-views": ["${baseFleet}"] }[variant] ?? [];

        function write(name, data) {
          mkdirSync(dirname(join(root, name)), { recursive: true });
          writeFileSync(join(root, name), data);
        }
        write("playwright-report/index.html", "<html>report</html>");
        write("${trace}", variant === "not-zip" ? "trace fixture" : zip);
        write(
          "${errorContext}",
          // "# " then 0xc3 0x28, which is not UTF-8, then a newline.
          { "not-utf8": Buffer.from("2320c3280a", "hex"), "md-nul": "# Context\0\n" }[variant] ?? markdown,
        );
        write(dir + "/notes.txt", "notes fixture\n");
        if (variant === "symlink") {
          write(dir + "/real.png", png);
          symlinkSync("real.png", join(root, "${screenshot}"));
        } else {
          write("${screenshot}", variant === "not-png" ? "screenshot fixture" : png);
        }
        if (variant === "symlink-video") {
          write(dir + "/real.webm", webm);
          symlinkSync("real.webm", join(root, "${video}"));
        } else {
          write("${video}", variant === "not-webm" ? "video fixture" : webm);
        }

        const counts = { expected: 0, unexpected: 0, skipped: 0, flaky: 0 };
        const tests = [];
        // Playwright's JSON reporter merges one spec's tests across projects.
        const specs = new Map();
        for (const view of views) write(view, png);
        // `added-case` runs one case main's policy does not name; `missing-case`
        // drops the last required case and `renamed-case` renames it.
        const required = requiredCases[config];
        const cases =
          {
            "added-case": [...required, "added.spec.ts::a case the pull request adds"],
            "missing-case": required.slice(0, -1),
            "renamed-case": [...required.slice(0, -1), required.at(-1) + " (renamed)"],
          }[variant] ?? required;
        const viewCase =
          cases.find((name) => name === "fleet-topology.spec.ts::every host and network in fleet.json is text in the diagrams") ??
          cases.at(-1);
        for (const project of projects) {
          for (const [index, name] of cases.entries()) {
            const passed = { status: "passed", retry: 0, failureKind: null, attachments: [] };
            const failed = { status: "failed", retry: 0, failureKind: "product", attachments: failure };
            let attempts = [passed];
            if (variant === "cap") {
              if (index < 4) attempts = [failed];
            } else if (project === projects[0] && name.startsWith("reader-journey.spec.ts::")) {
              if (failing) attempts = [failed];
              else if (variant === "passing" || variant === "recovered") attempts = [failed, { ...passed, retry: 1 }];
            }
            if (views.length > 0 && project === projects[0] && name === viewCase) {
              attempts = [{ ...passed, attachments: views }];
            }
            const outcome =
              attempts.at(-1).status === "failed" ? "unexpected" : attempts.length > 1 ? "flaky" : "expected";
            counts[outcome]++;
            const id = project + "-" + index;
            tests.push({ id, project, case: name, title: name, outcome, expectedStatus: "passed", attempts });
            const [file, title] = name.split("::");
            if (!specs.has(name)) specs.set(name, { file, title, tests: [] });
            specs.get(name).tests.push({
              projectName: project,
              expectedStatus: "passed",
              status: outcome,
              results: attempts.map(({ status, retry, attachments }) => ({
                status,
                retry,
                attachments: attachments.map((path) => ({ path })),
              })),
            });
          }
        }
        write(
          "playwright-report/completion.json",
          JSON.stringify({
            schemaVersion: 1,
            status: failing ? "failed" : "passed",
            projects,
            errors: variant === "invalid" ? [{ message: "worker crashed" }] : [],
            tests,
          }),
        );
        write(
          "playwright-report/results.json",
          JSON.stringify({ errors: [], stats: counts, suites: [{ specs: [...specs.values()] }] }),
        );
        write(
          "run.json",
          JSON.stringify({
            schemaVersion: 1,
            exitCode: failing ? 1 : 0,
            provenance: {
              site: "/nix/store/site",
              source: "/nix/store/source",
              dependencies: "/nix/store/dependencies",
              browsers: "/nix/store/browsers",
              node: "/nix/store/node",
              system,
              config,
              projects: projects.join(","),
              trace: "retain-on-failure",
              evidenceEpoch: "0",
            },
          }),
        );
      '';

      variants = [
        "passing"
        "recovered"
        "steady"
        "failing"
        "traversal"
        "absolute"
        "symlink"
        "not-png"
        "not-webm"
        "not-zip"
        "not-utf8"
        "md-nul"
        "symlink-video"
        "unknown-extension"
        "sanitised"
        "cap"
        "darwin"
        "negative-config"
        "invalid"
        "views"
        "base-views"
        "added-case"
        "missing-case"
        "renamed-case"
      ];

      # The report tools with the failing test renamed to unsafeTestName.
      # The validator admits only policy.ts's names, none of which holds a
      # backtick or a `|`, so the comment's sanitiser is otherwise
      # unreachable from a valid report.
      sanitisedTools = pkgs.runCommand "publish-evidence-sanitised-report-tools" { } ''
        cp -r ${reportTools} $out
        chmod -R u+w $out
        substituteInPlace $out/policy.ts \
          --replace-fail ${lib.escapeShellArg testName} ${lib.escapeShellArg unsafeTestName}
      '';
      # The real publisher with its interpolated validator path pointed at
      # sanitisedTools: nothing else of the program changes, and
      # --replace-fail proves the path it replaces is the validator's.
      sanitisedPublisher = pkgs.runCommand "publish-evidence-sanitised-policy" { } ''
        substitute ${publishEvidenceProgram} $out \
          --replace-fail ${reportTools}/validate-report.ts ${sanitisedTools}/validate-report.ts
        chmod +x $out
      '';

      reports = lib.genAttrs variants (
        variant:
        pkgs.runCommand "vanixiets-docs-e2e-report-${variant}"
          {
            nativeBuildInputs = [ pkgs.nodejs_24 ];
          }
          "node ${fixture} ${variant} $out ${
            if variant == "sanitised" then sanitisedTools else reportTools
          }/policy.ts"
      );

      # The stub's S3 endpoint stands in for R2 at a path prefix. It accepts
      # only requests SigV4-signed with a temporary credential whose session
      # token is an HS256 JWT signed by the parent secret, with the claims
      # authenticate-r2-temp-credentials.mdx sets. It refuses (403) keys
      # outside the token's prefixPaths and writes (PUT, DELETE) under an
      # object-read-only scope, as R2 does. Every S3 request is logged with
      # the scope and prefixPaths of its credential (null when refused
      # before the claims are known). A `fail` file holding `<METHOD> <key>`
      # makes that request return 500.
      server = pkgs.writeText "publish-evidence-stub-server.py" ''
        import base64
        import hashlib
        import hmac
        import json
        import os
        import pathlib
        import time
        import urllib.parse
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

        state = pathlib.Path(os.environ["STUB_STATE"])
        account = os.environ["STUB_ACCOUNT_ID"]
        access_key_id = os.environ["STUB_ACCESS_KEY_ID"]
        parent_secret = os.environ["STUB_PARENT_SECRET"].encode()
        task_token = os.environ["STUB_TASK_TOKEN"]
        repo = "/api/repos/github/cameronraysmith/vanixiets/builds"
        s3 = "/s3/"


        def b64url(data):
            return base64.urlsafe_b64decode(data + "=" * (-len(data) % 4))


        def sha256(data):
            return hashlib.sha256(data).hexdigest()


        def append(name, entry):
            with (state / name).open("a") as log:
                log.write(json.dumps(entry) + "\n")


        class Refused(Exception):
            pass


        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, status, body=b"", content_type="application/json"):
                self.send_response(status)
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(body)

            def handle_any(self):
                body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                # Every byte the stub receives, for the parent-secret check.
                with (state / "raw.log").open("ab") as raw:
                    raw.write(self.requestline.encode() + b"\n" + bytes(self.headers) + body + b"\n")
                append("requests.jsonl", {"method": self.command, "path": self.path})
                url = urllib.parse.urlsplit(self.path)
                if url.path.startswith(s3):
                    return self.s3(url, body)
                if self.command == "POST" and url.path == "/api/v1/pr-comment":
                    return self.pr_comment(body)
                if self.command != "GET":
                    return self.reply(405)
                github = "/github/repos/cameronraysmith/vanixiets"
                if url.path == github + "/commits":
                    branch = urllib.parse.parse_qs(url.query).get("sha", [""])[0]
                    fixture = state / "branches" / (branch + ".json")
                    if branch.isalnum() and fixture.is_file():
                        return self.reply(200, fixture.read_bytes())
                    return self.reply(404, b'{"message": "Not Found"}')
                if url.path.startswith(github + "/compare/"):
                    fixture = state / "compares" / (url.path[len(github + "/compare/"):] + ".json")
                    if fixture.is_file():
                        return self.reply(200, fixture.read_bytes())
                    return self.reply(404, b'{"message": "Not Found"}')
                if url.path.startswith("/github/repos/cameronraysmith/vanixiets/commits/"):
                    fixture = state / "trees" / (url.path.rsplit("/", 1)[1] + ".json")
                    if fixture.is_file():
                        return self.reply(200, fixture.read_bytes())
                    return self.reply(404, b'{"message": "Not Found"}')
                if url.path == repo and url.query:
                    query = urllib.parse.parse_qs(url.query)
                    if "commit" in query:
                        commit = query["commit"][0]
                        fixture = state / "commits" / (commit + ".json")
                        if commit.isalnum() and fixture.is_file():
                            return self.reply(200, fixture.read_bytes())
                    elif "page" in query:
                        fixture = state / "pages" / (query["page"][0] + ".json")
                        if query["page"][0].isdigit() and fixture.is_file():
                            return self.reply(200, fixture.read_bytes())
                    return self.reply(200, b'{"items": [], "page": 1, "has_next": false}')
                if url.path.startswith(repo + "/"):
                    fixture = state / "builds" / (url.path[len(repo) + 1:] + ".json")
                    if fixture.is_file():
                        return self.reply(200, fixture.read_bytes())
                self.reply(404)

            do_GET = do_PUT = do_POST = do_HEAD = do_DELETE = handle_any

            def pr_comment(self, body):
                payload = json.loads(body)
                authorization = self.headers.get("Authorization", "")
                append("comments.jsonl", {
                    "authorization": authorization,
                    "contentType": self.headers.get("Content-Type"),
                    "body": payload.get("body"),
                    "marker": payload.get("marker"),
                })
                if authorization != "Bearer " + task_token:
                    return self.reply(401, b'{"detail": "invalid task token"}')
                self.reply(200, b"{}")

            def verify(self, path, query, body):
                """The JWT claims, or Refused: the temporary credential and
                the SigV4 signature it keys."""
                token = self.headers.get("x-amz-security-token")
                authorization = self.headers.get("Authorization", "")
                scheme = "AWS4-HMAC-SHA256 "
                if not token or not authorization.startswith(scheme):
                    raise Refused("no temporary credential")
                decoded = base64.b64decode(token, validate=True).decode()
                if not decoded.startswith("jwt/"):
                    raise Refused("session token is not jwt/<jwt>")
                jwt = decoded[len("jwt/"):]
                header, payload, signature = jwt.split(".")
                expected = hmac.new(parent_secret, f"{header}.{payload}".encode(), hashlib.sha256).digest()
                if not hmac.compare_digest(b64url(signature), expected):
                    raise Refused("JWT not signed by the parent secret")
                if json.loads(b64url(header)) != {"alg": "HS256", "typ": "JWT"}:
                    raise Refused("JWT header")
                claims = json.loads(b64url(payload))
                now = time.time()
                if not (
                    claims.get("bucket") == "sciexp"
                    and claims.get("scope") in ("object-read-only", "object-read-write")
                    and claims.get("sub") == account
                    and claims.get("iss") == access_key_id
                    and claims.get("aud") == self.headers.get("Host")
                    and claims.get("exp", 0) - claims.get("iat", 0) == 900
                    and claims["iat"] - 60 <= now <= claims["exp"]
                    and set(claims.get("paths", {})) == {"prefixPaths", "objectPaths"}
                ):
                    raise Refused("JWT claims " + json.dumps(claims))
                fields = dict(part.split("=", 1) for part in authorization[len(scheme):].split(", "))
                credential = fields["Credential"].split("/")
                if credential[0] != access_key_id or credential[2:] != ["auto", "s3", "aws4_request"]:
                    raise Refused("credential scope " + fields["Credential"])
                signed = fields["SignedHeaders"].split(";")
                if not {"host", "x-amz-date", "x-amz-security-token"} <= set(signed):
                    raise Refused("unsigned headers " + fields["SignedHeaders"])
                payload_hash = self.headers.get("x-amz-content-sha256") or sha256(body)
                if payload_hash not in ("UNSIGNED-PAYLOAD", sha256(body)):
                    raise Refused("payload hash")
                canonical = "\n".join([
                    self.command,
                    path,
                    query,
                    "".join(name + ":" + " ".join(self.headers.get(name, "").split()) + "\n" for name in signed),
                    ";".join(signed),
                    payload_hash,
                ])
                string_to_sign = "\n".join([
                    "AWS4-HMAC-SHA256",
                    self.headers["x-amz-date"],
                    "/".join(credential[1:]),
                    sha256(canonical.encode()),
                ])
                key = ("AWS4" + sha256(jwt.encode())).encode()
                for part in credential[1:]:
                    key = hmac.new(key, part.encode(), hashlib.sha256).digest()
                if not hmac.compare_digest(
                    hmac.new(key, string_to_sign.encode(), hashlib.sha256).hexdigest(), fields["Signature"]
                ):
                    raise Refused("SigV4 signature")
                return claims

            def s3(self, url, body):
                bucket, _, key = url.path[len(s3):].partition("/")
                entry = {
                    "method": self.command,
                    "key": key,
                    "contentType": self.headers.get("Content-Type"),
                    "ifNoneMatch": self.headers.get("If-None-Match"),
                    "scope": None,
                    "prefix": None,
                }
                try:
                    claims = self.verify(url.path, url.query, body)
                except (Refused, KeyError, ValueError) as e:
                    append("s3.jsonl", {**entry, "status": 403, "refused": str(e)})
                    return self.reply(403, b"AccessDenied", "application/xml")
                paths = claims["paths"]
                entry.update(scope=claims["scope"], prefix=paths["prefixPaths"])
                if bucket != "sciexp" or not (
                    any(key.startswith(p) for p in paths["prefixPaths"]) or key in paths["objectPaths"]
                ):
                    append("s3.jsonl", {**entry, "status": 403, "refused": "outside the token paths"})
                    return self.reply(403, b"AccessDenied", "application/xml")
                if claims["scope"] == "object-read-only" and self.command in ("PUT", "DELETE"):
                    append("s3.jsonl", {**entry, "status": 403, "refused": "read-only scope"})
                    return self.reply(403, b"AccessDenied", "application/xml")
                fail = state / "fail"
                if fail.is_file() and fail.read_text().split() == [self.command, key]:
                    append("s3.jsonl", {**entry, "status": 500})
                    return self.reply(500, b"InternalError", "application/xml")
                obj = state / "objects" / key
                if self.command in ("GET", "HEAD"):
                    status = 200 if obj.is_file() else 404
                    append("s3.jsonl", {**entry, "status": status})
                    if status == 200:
                        return self.reply(200, obj.read_bytes(), "application/octet-stream")
                    return self.reply(404, b"NoSuchKey", "application/xml")
                if self.command == "DELETE":
                    obj.unlink(missing_ok=True)
                    append("s3.jsonl", {**entry, "status": 204})
                    return self.reply(204)
                if self.command != "PUT":
                    append("s3.jsonl", {**entry, "status": 405})
                    return self.reply(405)
                if self.headers.get("If-None-Match") == "*" and obj.exists():
                    status = 412
                else:
                    status = 200
                    obj.parent.mkdir(parents=True, exist_ok=True)
                    obj.write_bytes(body)
                append("s3.jsonl", {**entry, "status": status})
                self.reply(status, b"", "application/xml")


        httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        (state / "port.tmp").write_text(str(httpd.server_port))
        (state / "port.tmp").rename(state / "port")
        httpd.serve_forever()
      '';

      # python3 client.py <method> <url> <scope> <prefix>: one S3 request
      # signed exactly as the publisher's, with a temporary credential this
      # client mints from CLIENT_PARENT_SECRET for <scope> on <prefix>; prints
      # the HTTP status. The negative controls use it to show the stub
      # enforces what the publisher's credentials claim.
      client = pkgs.writeText "publish-evidence-s3-client.py" ''
        import base64
        import hashlib
        import hmac
        import json
        import os
        import sys
        import time
        import urllib.error
        import urllib.parse
        import urllib.request

        method, url, scope, prefix = sys.argv[1:5]
        secret = os.environ["CLIENT_PARENT_SECRET"].encode()
        account = os.environ["CLIENT_ACCOUNT_ID"]
        access_key_id = os.environ["CLIENT_ACCESS_KEY_ID"]


        def b64url(data):
            return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


        parts = urllib.parse.urlsplit(url)
        iat = int(time.time())
        claims = {
            "bucket": "sciexp",
            "scope": scope,
            "paths": {"prefixPaths": [prefix], "objectPaths": []},
            "sub": account,
            "iss": access_key_id,
            "aud": parts.netloc,
            "iat": iat,
            "exp": iat + 900,
        }
        signing_input = b64url(json.dumps({"alg": "HS256", "typ": "JWT"}).encode()) + "." + b64url(json.dumps(claims).encode())
        jwt = signing_input + "." + b64url(hmac.new(secret, signing_input.encode(), hashlib.sha256).digest())
        body = b"negative control" if method == "PUT" else b""
        amz_date = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        scope_path = amz_date[:8] + "/auto/s3/aws4_request"
        headers = {
            "host": parts.netloc,
            "x-amz-content-sha256": hashlib.sha256(body).hexdigest(),
            "x-amz-date": amz_date,
            "x-amz-security-token": base64.b64encode(("jwt/" + jwt).encode()).decode(),
        }
        signed = sorted(headers)
        canonical = "\n".join([
            method,
            parts.path,
            parts.query,
            "".join(name + ":" + headers[name] + "\n" for name in signed),
            ";".join(signed),
            headers["x-amz-content-sha256"],
        ])
        string_to_sign = "\n".join([
            "AWS4-HMAC-SHA256",
            amz_date,
            scope_path,
            hashlib.sha256(canonical.encode()).hexdigest(),
        ])
        key = ("AWS4" + hashlib.sha256(jwt.encode()).hexdigest()).encode()
        for part in scope_path.split("/"):
            key = hmac.new(key, part.encode(), hashlib.sha256).digest()
        signature = hmac.new(key, string_to_sign.encode(), hashlib.sha256).hexdigest()
        request_headers = {
            "Host": parts.netloc,
            "x-amz-content-sha256": headers["x-amz-content-sha256"],
            "x-amz-date": amz_date,
            "x-amz-security-token": headers["x-amz-security-token"],
            "Authorization": "AWS4-HMAC-SHA256 Credential=" + access_key_id + "/" + scope_path
            + ", SignedHeaders=" + ";".join(signed) + ", Signature=" + signature,
        }
        if method == "PUT":
            request_headers["Content-Type"] = "application/octet-stream"
        request = urllib.request.Request(
            url, data=body if method == "PUT" else None, method=method, headers=request_headers
        )
        try:
            with urllib.request.urlopen(request) as response:
                print(response.status)
        except urllib.error.HTTPError as e:
            print(e.code)
      '';

      publish-evidence-rehearsal =
        pkgs.runCommand "publish-evidence-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.diffutils
              pkgs.findutils
              pkgs.gnugrep
              pkgs.jq
              pkgs.nix
              pkgs.nodejs_24
              pkgs.python3
            ];
            meta.description = "behavioural check: publish-evidence event and main against a loopback nixbot API and chroot store";
          }
          ''
            set -euo pipefail

            # The fixtures the publisher's own checks reject are otherwise
            # valid evidence; the invalid one fails the validator itself.
            for report in ${
              lib.concatMapStringsSep " " (v: reports.${v}) [
                "passing"
                "recovered"
                "steady"
                "failing"
                "traversal"
                "symlink"
                "not-png"
                "not-webm"
                "not-zip"
                "not-utf8"
                "md-nul"
                "symlink-video"
                "unknown-extension"
                "cap"
                "darwin"
                "negative-config"
                "views"
                "base-views"
              ]
            }; do
              node ${reportTools}/validate-report.ts validate "$report" > /dev/null \
                || { echo "control: fixture $report is not valid evidence" >&2; exit 1; }
            done
            for report in ${reports.invalid} ${reports.absolute} ${reports.sanitised} ${reports.added-case} ${reports.missing-case} ${reports.renamed-case}; do
              status=0
              node ${reportTools}/validate-report.ts validate "$report" > /dev/null 2>&1 || status=$?
              [ "$status" = 2 ] || { echo "control: validator exited $status for $report, expected 2" >&2; exit 1; }
            done
            # The sanitised fixture is valid only under its own policy.
            node ${sanitisedTools}/validate-report.ts validate ${reports.sanitised} > /dev/null \
              || { echo "control: fixture ${reports.sanitised} is not valid evidence under its policy" >&2; exit 1; }
            # The publisher's `publish` mode takes main's cases as a subset:
            # the added case is valid there, a dropped or renamed one is not.
            node ${reportTools}/validate-report.ts publish ${reports.added-case} > /dev/null \
              || { echo "control: fixture ${reports.added-case} is not valid under publish" >&2; exit 1; }
            for report in ${reports.missing-case} ${reports.renamed-case}; do
              status=0
              node ${reportTools}/validate-report.ts publish "$report" > /dev/null 2>&1 || status=$?
              [ "$status" = 2 ] || { echo "control: publish exited $status for $report, expected 2" >&2; exit 1; }
            done

            export HOME=$TMPDIR
            export NIX_REMOTE="local?root=$TMPDIR/store-root"
            export NIX_CONFIG="substituters ="
            for report in ${lib.concatMapStringsSep " " (v: reports.${v}) variants}; do
              mkdir -p "$TMPDIR/store-root$report"
              printf '%s\n\n0\n' "$report" | nix-store --register-validity
              nix-store --realise "$report" > /dev/null
            done
            if nix-store --realise ${unrealisable} > /dev/null 2>&1; then
              echo "control: the chroot store realised an unregistered path" >&2
              exit 1
            fi

            export STUB_STATE=$TMPDIR/stub
            mkdir -p "$STUB_STATE/builds" "$STUB_STATE/commits" "$STUB_STATE/objects" "$STUB_STATE/trees" "$STUB_STATE/pages" \
              "$STUB_STATE/compares" "$STUB_STATE/branches"
            touch "$STUB_STATE/raw.log"
            STUB_ACCOUNT_ID=${accountId} STUB_ACCESS_KEY_ID=${accessKeyId} \
              STUB_PARENT_SECRET=${parentSecret} STUB_TASK_TOKEN=${taskToken} \
              python3 ${server} &
            server_pid=$!
            # Teardown never decides the verdict: the rows do. The server may
            # already be gone, so neither kill nor wait may fail the trap.
            trap 'kill "$server_pid" 2> /dev/null || :; wait "$server_pid" 2> /dev/null || :' EXIT
            for _ in $(seq 600); do
              [ -f "$STUB_STATE/port" ] && break
              kill -0 "$server_pid" 2> /dev/null \
                || { echo "control: the stub API server exited before listening" >&2; exit 1; }
              sleep 0.1
            done
            [ -f "$STUB_STATE/port" ] || { echo "control: the stub API server did not listen within 60s" >&2; exit 1; }
            port="$(cat "$STUB_STATE/port")"

            export NIXBOT_API_URL="http://127.0.0.1:$port"
            export NIXBOT_EVENT_KIND=build_finished
            export NIXBOT_EVENT_JSON=$TMPDIR/event.json
            export NIXBOT_API_TOKEN=${taskToken}
            export R2_EVIDENCE_ACCESS_KEY_ID=${accessKeyId}
            export R2_EVIDENCE_SECRET_ACCESS_KEY=${parentSecret}
            export CLOUDFLARE_ACCOUNT_ID=${accountId}
            export PUBLISH_EVIDENCE_S3_ENDPOINT="http://127.0.0.1:$port/s3"
            export PUBLISH_EVIDENCE_GITHUB_API_URL="http://127.0.0.1:$port/github"
            pub=$TMPDIR/pub
            mkdir "$pub"

            fail() {
              echo "row '$name': $*" >&2
              exit 1
            }
            # reset: fresh request, S3 and comment logs for the next row.
            reset() {
              : > "$STUB_STATE/requests.jsonl"
              : > "$STUB_STATE/s3.jsonl"
              : > "$STUB_STATE/comments.jsonl"
            }
            # run <name> <program args...>: runs $publisher (publish-evidence
            # unless a row says otherwise) with fresh logs and records the
            # exit status. Each row's S3 requests are also kept, tagged with
            # the row, for assertions across rows.
            publisher=${publishEvidenceProgram}
            run() {
              name=$1
              shift
              echo "--- $name"
              reset
              output="$TMPDIR/rows/$name"
              mkdir -p "$(dirname "$output")"
              status=0
              "$publisher" "$@" > "$output" 2>&1 || status=$?
              cat "$output"
              jq -c --arg row "$name" '. + {row: $row}' "$STUB_STATE/s3.jsonl" >> "$TMPDIR/s3-rows.jsonl"
            }
            expect_status() {
              [ "$status" = "$1" ] || fail "exit status $status, expected $1"
            }
            expect_line() {
              grep -qxF -- "$1" "$output" || fail "missing output line: $1"
            }
            # expect_lines <line...>: exactly these PUBLISH-EVIDENCE lines, in
            # order (none when called without arguments).
            expect_lines() {
              local actual expected
              actual="$(grep '^PUBLISH-EVIDENCE:' "$output" || :)"
              expected="$(printf '%s\n' "$@")"
              [ "$actual" = "$expected" ] \
                || fail "PUBLISH-EVIDENCE lines $(jq -Rsc . <<< "$actual"), expected $(jq -Rsc . <<< "$expected")"
            }
            # expect_build_requests <build number|none>: the requests made.
            expect_build_requests() {
              local expected='[]'
              [ "$1" = none ] || expected="$(jq -nc --arg path "/api/repos/github/cameronraysmith/vanixiets/builds/$1" '[{method: "GET", path: $path}]')"
              jq -se --argjson expected "$expected" '. == $expected' "$STUB_STATE/requests.jsonl" > /dev/null \
                || fail "requests $(jq -sc . "$STUB_STATE/requests.jsonl"), expected $expected"
            }
            # rejected <build number|none> <message> <out>: exit 1 with the
            # message, and no publication at <out>.
            rejected() {
              expect_status 1
              expect_line "error: $2"
              expect_build_requests "$1"
              [ ! -e "$3" ] || fail "rejected run created $3"
            }

            # build <number> <aggregate status> <commit> <attributes json> [<tree>]
            build() {
              jq -n --argjson n "$1" --arg status "$2" --arg rev "$3" --argjson attributes "$4" --arg tree "''${5:-}" \
                '{build: {number: $n, status: $status, commit_sha: $rev, tree_hash: (if $tree == "" then null else $tree end)}, attributes: $attributes}' \
                > "$STUB_STATE/builds/$1.json"
            }
            # eval_failed_build <number> <aggregate status> <commit>: a build
            # whose evaluation failed, with an error and no attributes, as
            # nixbot records one.
            eval_failed_build() {
              jq -n --argjson n "$1" --arg status "$2" --arg rev "$3" \
                '{build: {number: $n, status: $status, commit_sha: $rev, tree_hash: null,
                  error: "nix-eval-jobs failed with exit code 1:\nerror: cannot update unlocked flake input"}, attributes: []}' \
                > "$STUB_STATE/builds/$1.json"
            }
            # attr <name> <status> <out> [<cached>]: one attribute entry.
            attr() {
              jq -nc --arg attr "$1" --arg status "$2" --arg out "$3" --argjson cached "''${4:-false}" \
                '{attr: $attr, system: "x86_64-linux", status: $status, cached: $cached, outputs: {out: $out}}'
            }
            report() {
              attr ${reportAttr} "$@"
            }
            # event <number json> [<status> [<rev> [<pull request number>
            # [<head rev> [<base ref>]]]]]: the build_finished or
            # pull_request payload, with a pullRequest when numbered whose
            # headRev is <head rev>, by default (or when empty) the build's
            # rev (a fresh build of the head), and whose baseRef, when given,
            # is <base ref>.
            event() {
              jq -n --argjson n "$1" --arg status "''${2:-succeeded}" --arg rev "''${3:-${rev}}" --arg pr "''${4:-}" \
                --arg head "''${5:-''${3:-${rev}}}" --arg base "''${6:-}" \
                '{build: {number: $n, url: "https://nixbot.example/builds/\($n)", status: $status,
                  branch: "main", rev: $rev, previousStatus: "succeeded", failedAttrs: []}}
                + if $pr == "" then {} else {pullRequest: ({number: ($pr | tonumber), title: "evidence",
                  url: "https://github.com/cameronraysmith/vanixiets/pull/\($pr)", headRev: $head}
                  + if $base == "" then {} else {baseRef: $base} end)} end' \
                > "$NIXBOT_EVENT_JSON"
            }
            other="$(attr checks.x86_64-linux.other succeeded /nix/store/00000000000000000000000000000000-other)"

            # obs <report>: the contract's <obs>, the first 32 hex of the
            # SHA-256 of the compact identity [attribute, outPath] (no
            # newline), computed here independently of the publisher.
            obs() {
              printf '["%s","%s"]' ${reportAttr} "$1" | sha256sum | cut -c1-32
            }

            # expect_receipt <receipt> <report> <passed> <counts json>
            # <destination json|null> <file...>: the exact schemaVersion 3
            # receipt of <report>'s bundle <file...>: content only, nothing
            # of the build that carried the report.
            expect_receipt() {
              local receipt=$1 report=$2 passed=$3 counts=$4 destination=$5
              shift 5
              local files
              files="$(for file in "$@"; do
                jq -nc --arg path "$file" --arg sha256 "$(sha256sum "$report/$file" | cut -d' ' -f1)" \
                  --argjson bytes "$(wc -c < "$report/$file")" '{path: $path, sha256: $sha256, bytes: $bytes}'
              done | jq -sc .)"
              jq -e \
                --arg report "$report" \
                --arg obs "$(obs "$report")" \
                --argjson passed "$passed" \
                --argjson counts "$counts" \
                --argjson files "$files" \
                --argjson destination "$destination" \
                --slurpfile run "$report/run.json" \
                '({
                  schemaVersion: 3,
                  identity: {attribute: "${reportAttr}", outPath: $report},
                  obs: $obs,
                  attribute: "${reportAttr}",
                  outPath: $report,
                  reportProvenance: $run[0].provenance,
                  verdict: {passed: $passed, counts: $counts},
                  files: $files
                } + if $destination == null then {} else {destination: $destination} end) as $expected
                | . == $expected and keys_unsorted == ($expected | keys_unsorted)' "$receipt" > /dev/null \
                || fail "unexpected receipt: $(cat "$receipt")"
            }

            # expect_published <dir> <report> <build> <passed> <counts json>
            # <file...>: the exact bundle and receipt.
            expect_published() {
              local dir=$1 report=$2 number=$3 passed=$4 counts=$5
              shift 5
              expect_status 0
              expect_lines "PUBLISH-EVIDENCE: published (report $(obs "$report"), passed=$passed)"
              expect_build_requests "$number"
              expect_bundle "$dir" "$report" "$@"
              expect_receipt "$dir/receipt.json" "$report" "$passed" "$counts" null "$@"
            }
            # expect_bundle <dir> <report> <file...>: <dir> holds exactly the
            # report's <file...> and a receipt, all regular files.
            expect_bundle() {
              local dir=$1 report=$2
              shift 2
              (cd "$dir" && find . -mindepth 1 \( -type f -o -type l \) -printf '%P\n' | LC_ALL=C sort) > "$TMPDIR/bundle"
              printf '%s\n' "$@" receipt.json | LC_ALL=C sort | diff - "$TMPDIR/bundle" \
                || fail "unexpected bundle contents"
              find "$dir" -type l | grep -q . && fail "bundle holds a symlink"
              for file in "$@"; do
                cmp "$report/$file" "$dir/$file" || fail "$file differs from the report"
              done
            }
            # Bundles in the publisher's order (LC_ALL=C), as the receipt
            # lists them: every attachment of the failed attempt, a .txt
            # never.
            bundle=(playwright-report/completion.json run.json ${errorContext} ${screenshot} ${trace} ${video})
            unknown_bundle=(playwright-report/completion.json run.json ${screenshot} ${trace})
            steady_bundle=(playwright-report/completion.json run.json)
            # Every fixture holds one test per policy.ts case and engine; the
            # passing report has one flaky test, the failing one one failure.
            tests="$(jq '.tests | length' ${reports.steady}/playwright-report/completion.json)"
            passing_counts="{\"expected\": $((tests - 1)), \"unexpected\": 0, \"skipped\": 0, \"flaky\": 1}"
            failing_counts="{\"expected\": $((tests - 1)), \"unexpected\": 1, \"skipped\": 0, \"flaky\": 0}"
            steady_counts="{\"expected\": $tests, \"unexpected\": 0, \"skipped\": 0, \"flaky\": 0}"
            p_obs="$(obs ${reports.passing})"
            f_obs="$(obs ${reports.failing})"
            s_obs="$(obs ${reports.steady})"

            # --- publication

            build 21 succeeded ${rev} "[$other, $(report succeeded ${reports.passing})]"
            event 21
            run passing event --out "$pub/passing"
            expect_published "$pub/passing" ${reports.passing} 21 true "$passing_counts" "''${bundle[@]}"
            cp -a "$pub/passing" "$TMPDIR/passing.snapshot"

            run repeat event --out "$pub/passing"
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unchanged (report $p_obs, passed=true)"
            diff -r "$TMPDIR/passing.snapshot" "$pub/passing" || fail "repeat changed the publication"

            # An empty destination is accepted, and a fresh publication of the
            # same report reproduces the bytes.
            mkdir "$pub/fresh"
            run fresh event --out "$pub/fresh"
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: published (report $p_obs, passed=true)"
            diff -r "$TMPDIR/passing.snapshot" "$pub/fresh" || fail "republication is not byte-identical"

            # A completed product failure is evidence, also from a failed
            # aggregate build (the verdict attribute failed alongside it).
            build 22 failed ${rev} "[$(report succeeded ${reports.failing})]"
            event 22 failed
            run failing event --out "$pub/failing"
            expect_published "$pub/failing" ${reports.failing} 22 false "$failing_counts" "''${bundle[@]}"

            # Another build of the same report, even a skipped_local
            # attribute's cached one, reproduces the receipt byte for byte.
            build 23 succeeded ${rev} "[$(report skipped_local ${reports.passing} true)]"
            event 23
            run skipped-local-cached event --out "$pub/cached"
            expect_published "$pub/cached" ${reports.passing} 23 true "$passing_counts" "''${bundle[@]}"
            diff -r "$TMPDIR/passing.snapshot" "$pub/cached" || fail "another build's publication of the report differs"

            # --- destinations

            build 24 succeeded ${rev} "[$(report succeeded ${reports.passing})]"
            event 24
            run other-build-same-report event --out "$pub/passing"
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unchanged (report $p_obs, passed=true)"
            diff -r "$TMPDIR/passing.snapshot" "$pub/passing" || fail "another build of the report changed the publication"

            build 37 succeeded ${rev} "[$(report succeeded ${reports.failing})]"
            event 37
            run other-identity event --out "$pub/passing"
            expect_status 1
            expect_line "error: --out $pub/passing holds the receipt of another publication [\"${reportAttr}\",\"${reports.passing}\"]; refusing to overwrite it"
            diff -r "$TMPDIR/passing.snapshot" "$pub/passing" || fail "the existing publication changed"

            # The same identity with other bytes is never overwritten either.
            cp -a "$TMPDIR/passing.snapshot" "$pub/tampered"
            jq '.verdict.passed = false' "$TMPDIR/passing.snapshot/receipt.json" > "$pub/tampered/receipt.json"
            cp -a "$pub/tampered" "$TMPDIR/tampered.snapshot"
            event 21
            run out-same-report-differs event --out "$pub/tampered"
            expect_status 1
            expect_line "error: --out $pub/tampered holds a different publication of report $p_obs; refusing to overwrite it"
            diff -r "$TMPDIR/tampered.snapshot" "$pub/tampered" || fail "the tampered publication changed"

            mkdir "$pub/occupied"
            touch "$pub/occupied/unrelated"
            run occupied event --out "$pub/occupied"
            expect_status 1
            expect_line "error: --out $pub/occupied is neither empty nor a publication; refusing to overwrite it"
            [ "$(ls -A "$pub/occupied")" = unrelated ] || fail "the occupied destination changed"

            run missing-out event
            expect_status 2
            expect_line "error: one of --out or --upload is required"
            expect_build_requests none

            # --- unavailable evidence: reported, never rebuilt

            # An evaluated failed build without the report attribute is a
            # fault, not a build that stopped before the report.
            build 25 failed ${rev} "[$other]"
            event 25 failed
            run missing-attr event --out "$pub/missing-attr"
            rejected 25 "evidence unavailable: nixbot build 25 has no attribute ${reportAttr}" "$pub/missing-attr"

            # A failed report in a build nixbot records as succeeded, and an
            # evaluation error on a succeeded build, are faults too.
            build 68 succeeded ${rev} "[$(report failed ${reports.passing})]"
            event 68
            run failed-attr-succeeded-build event --out "$pub/failed-attr-succeeded-build"
            rejected 68 "evidence unavailable: nixbot build 68 attribute ${reportAttr} is \"failed\"" \
              "$pub/failed-attr-succeeded-build"

            eval_failed_build 69 succeeded ${rev}
            event 69
            run eval-error-succeeded-build event --out "$pub/eval-error-succeeded-build"
            rejected 69 "evidence unavailable: nixbot build 69 has no attribute ${reportAttr}" \
              "$pub/eval-error-succeeded-build"

            build 27 succeeded ${rev} "[$(report succeeded ${unrealisable})]"
            event 27
            run unrealisable event --out "$pub/unrealisable"
            rejected 27 "evidence unavailable: cannot realise ${unrealisable}" "$pub/unrealisable"

            # --- no report: a failed build that stopped before the report
            # declines, publishing nothing.

            # declined <build number> <status> <out>: exit 0 with the no
            # report line, the build's one request, and nothing at <out>.
            declined() {
              expect_status 0
              expect_lines "PUBLISH-EVIDENCE: no report (build $1: $2)"
              expect_build_requests "$1"
              [ ! -e "$3" ] || fail "a declined run created $3"
            }

            # The report's own derivation failed (the Playwright
            # browser-revision guard fails it so).
            build 26 failed ${rev} "[$other, $(report failed ${reports.passing})]"
            event 26 failed
            run no-report-failed event --out "$pub/no-report-failed"
            declined 26 failed "$pub/no-report-failed"

            build 66 failed ${rev} "[$(report dependency_failed ${reports.passing})]"
            event 66 failed
            run no-report-dependency-failed event --out "$pub/no-report-dependency-failed"
            declined 66 dependency_failed "$pub/no-report-dependency-failed"

            eval_failed_build 67 failed ${rev}
            event 67 failed
            run no-report-eval-failed event --out "$pub/no-report-eval-failed"
            declined 67 "evaluation failed" "$pub/no-report-eval-failed"

            event 28
            run build-not-found event --out "$pub/not-found"
            rejected 28 "evidence unavailable: cannot fetch nixbot build 28 from $NIXBOT_API_URL/api/repos/github/cameronraysmith/vanixiets/builds/28" "$pub/not-found"

            # --- rejected evidence

            # reject <name> <build> <report> <message>: publishing <report>
            # from build <build> is rejected with <message>.
            reject() {
              build "$2" succeeded ${rev} "[$(report succeeded "$3")]"
              event "$2"
              run "$1" event --out "$pub/$1"
              rejected "$2" "evidence rejected: $4" "$pub/$1"
            }
            reject traversal 29 ${reports.traversal} \
              'attachment path is not normalised "test-results/reader-journey-chromium/../reader-journey-chromium/test-failed-1.png"'
            reject absolute 30 ${reports.absolute} \
              'absolute attachment path "${reports.absolute}/${screenshot}"'
            reject symlink 31 ${reports.symlink} "symlink in the report: ${screenshot}"
            reject not-png 32 ${reports.not-png} 'attachment is not PNG data "${screenshot}"'
            # Each selected attachment's bytes must match its extension:
            # EBML for .webm, a ZIP local file header for .zip, UTF-8
            # without NUL for .md.
            reject not-webm 60 ${reports.not-webm} 'attachment is not WebM data "${video}"'
            reject not-zip 61 ${reports.not-zip} 'attachment is not ZIP data "${trace}"'
            reject not-utf8 62 ${reports.not-utf8} 'attachment is not UTF-8 text "${errorContext}"'
            reject md-nul 63 ${reports.md-nul} 'attachment is not UTF-8 text "${errorContext}"'
            reject symlink-video 64 ${reports.symlink-video} "symlink in the report: ${video}"
            reject system-mismatch 33 ${reports.darwin} \
              'report provenance {"system":"aarch64-darwin","config":"playwright.config.ts"} does not match ${reportAttr} {"system":"x86_64-linux","config":"playwright.config.ts"}'
            reject config-mismatch 34 ${reports.negative-config} \
              'report provenance {"system":"x86_64-linux","config":"playwright.negative.config.ts"} does not match ${reportAttr} {"system":"x86_64-linux","config":"playwright.config.ts"}'
            reject invalid-evidence 35 ${reports.invalid} \
              "invalid report: Invalid Playwright evidence: runner infrastructure error"

            # A pull request's report is judged by main's policy: a case it
            # adds publishes, held to shape only; a required case it drops or
            # renames is rejected, naming the first one missing.
            last_case="$(jq -r '.tests[-1].case' ${reports.steady}/playwright-report/completion.json)"
            build 95 succeeded ${rev} "[$(report succeeded ${reports.added-case})]"
            event 95
            run added-case event --out "$pub/added-case"
            expect_published "$pub/added-case" ${reports.added-case} 95 true \
              "{\"expected\": $((tests + 3)), \"unexpected\": 0, \"skipped\": 0, \"flaky\": 0}" "''${steady_bundle[@]}"
            reject missing-case 96 ${reports.missing-case} \
              "invalid report: Invalid Playwright evidence: missing required scenario: chromium::$last_case"
            reject renamed-case 97 ${reports.renamed-case} \
              "invalid report: Invalid Playwright evidence: missing required scenario: chromium::$last_case"

            # unknown-extension: an attachment of another extension is
            # ignored; the bundle and receipt hold only the selected files.
            build 65 failed ${rev} "[$(report succeeded ${reports.unknown-extension})]"
            event 65 failed
            run unknown-extension event --out "$pub/unknown-extension"
            expect_published "$pub/unknown-extension" ${reports.unknown-extension} 65 false "$failing_counts" \
              "''${unknown_bundle[@]}"

            build 36 succeeded ${otherRev} "[$(report succeeded ${reports.passing})]"
            event 36
            run rev-mismatch event --out "$pub/rev-mismatch"
            rejected 36 "evidence rejected: nixbot build 36 is {\"number\":36,\"rev\":\"${otherRev}\"}, not the event's build 36 at ${rev}" "$pub/rev-mismatch"

            # --- events rejected before any request

            # wrong-kind: `event` takes build_finished and pull_request only.
            event 21
            NIXBOT_EVENT_KIND=pull_request_closed
            run wrong-kind event --out "$pub/wrong-kind"
            rejected none "expected a build_finished or pull_request event, got pull_request_closed" "$pub/wrong-kind"
            NIXBOT_EVENT_KIND=build_finished

            event '"21; touch pwned"'
            run malformed-number event --out "$pub/malformed-number"
            rejected none "malformed event (build=\"21; touch pwned\" rev=\"${rev}\")" "$pub/malformed-number"

            event 21 succeeded 0123456
            run malformed-rev event --out "$pub/malformed-rev"
            rejected none "malformed event (build=21 rev=\"0123456\")" "$pub/malformed-rev"

            event 21 succeeded ${rev} 9 abc
            run malformed-head event --out "$pub/malformed-head"
            rejected none "malformed event (pullRequest.headRev=\"abc\")" "$pub/malformed-head"

            # --- upload: the stub's S3 endpoint and nixbot's pr-comment API

            objects=$STUB_STATE/objects
            ttl90=${evidenceKeyRoot}/ttl-90d
            ttl30=${evidenceKeyRoot}/ttl-30d

            # Control (unsigned-put): the stub refuses a request without the
            # temporary credential, so the accepted uploads below were signed.
            python3 -c 'import sys, urllib.request, urllib.error
            try:
                urllib.request.urlopen(urllib.request.Request(sys.argv[1], data=b"x", method="PUT"))
            except urllib.error.HTTPError as e:
                sys.exit(e.code != 403)
            sys.exit(1)' "$PUBLISH_EVIDENCE_S3_ENDPOINT/sciexp/$ttl30/v1/unsigned" \
              || { echo "control: the stub S3 endpoint accepted an unsigned PUT" >&2; exit 1; }
            [ ! -e "$objects/$ttl30/v1/unsigned" ] \
              || { echo "control: the stub stored an unsigned PUT" >&2; exit 1; }

            # req <method> <status> <credential> <key> [<content type>
            # [<If-None-Match>]]: one S3 request as the stub logs it, signed by
            # credential ro (object-read-only on ttl-90d/), rw30 or rw90
            # (object-read-write on ttl-30d/ or ttl-90d/).
            req() {
              jq -nc --arg method "$1" --argjson status "$2" --arg credential "$3" --arg key "$4" \
                --arg type "''${5:-}" --arg inm "''${6:-}" --arg root ${evidenceKeyRoot} '
                {method: $method, key: $key,
                  contentType: (if $type == "" then null else $type end),
                  ifNoneMatch: (if $inm == "" then null else $inm end),
                  status: $status}
                + ({
                  ro: {scope: "object-read-only", prefix: ["\($root)/ttl-90d/"]},
                  rw30: {scope: "object-read-write", prefix: ["\($root)/ttl-30d/"]},
                  rw90: {scope: "object-read-write", prefix: ["\($root)/ttl-90d/"]}
                } | .[$credential])'
            }
            s3_log() {
              jq -sc '[.[] | {method, key, contentType, ifNoneMatch, status, scope, prefix}]' "$STUB_STATE/s3.jsonl"
            }
            # expect_s3 <requests...>: exactly these S3 requests (JSON lines,
            # several per argument allowed), in order; none without arguments.
            expect_s3() {
              local expected
              expected="$(printf '%s\n' "$@" | jq -sc .)"
              [ "$(s3_log)" = "$expected" ] || fail "S3 requests $(s3_log), expected $expected"
            }
            # upload <credential> <prefix> <file...>: the requests of an
            # upload to an empty prefix: the receipt read, every file with
            # its extension's Content-Type, the receipt last and conditional.
            upload() {
              local credential=$1 prefix=$2 file type
              shift 2
              req GET 404 "$credential" "$prefix/receipt.json"
              for file in "$@"; do
                case "$file" in
                  *.png) type=image/png ;;
                  *.webm) type=video/webm ;;
                  *.zip) type=application/zip ;;
                  *.md) type="text/plain; charset=utf-8" ;;
                  *.json) type=application/json ;;
                  *) fail "upload: no Content-Type for $file" ;;
                esac
                req PUT 200 "$credential" "$prefix/$file" "$type"
              done
              req PUT 200 "$credential" "$prefix/receipt.json" application/json '*'
            }
            # destination <tier> <obs>: the receipt's destination object.
            destination() {
              jq -nc --arg prefix "${evidenceKeyRoot}/$1/v1/$2/" --arg tier "$1" --arg url "${evidenceOrigin}/$1/v1/$2/" \
                '{bucket: "sciexp", prefix: $prefix, tier: $tier, url: $url}'
            }
            # expect_api <request...>: the nixbot API requests ({method, path}),
            # S3 aside, in order.
            expect_api() {
              local expected
              expected="$(printf '%s\n' "$@" | jq -sc .)"
              jq -se --argjson expected "$expected" '[.[] | select(.path | startswith("/s3/") | not)] == $expected' \
                "$STUB_STATE/requests.jsonl" > /dev/null \
                || fail "requests $(jq -sc . "$STUB_STATE/requests.jsonl"), expected $expected"
            }
            api_build() {
              jq -nc --arg path "/api/repos/github/cameronraysmith/vanixiets/builds/$1" '{method: "GET", path: $path}'
            }
            api_comment='{"method": "POST", "path": "/api/v1/pr-comment"}'
            # expect_comments <count>: exactly <count> pr-comment requests, each
            # with the task token, as JSON, upserting the evidence marker.
            expect_comments() {
              jq -se --argjson n "$1" 'length == $n and all(.[];
                  .authorization == "Bearer ${taskToken}"
                  and .contentType == "application/json"
                  and .marker == "vanixiets-browser-evidence")' "$STUB_STATE/comments.jsonl" > /dev/null \
                || fail "comments $(jq -sc . "$STUB_STATE/comments.jsonl"), expected $1"
            }
            expect_no_comment() {
              expect_comments 0
            }
            # expect_comment_has <needle...>: the row's one comment body holds
            # every needle.
            expect_comment_has() {
              printf '%s\n' "$@" | jq -nRe --slurpfile comments "$STUB_STATE/comments.jsonl" \
                'all(inputs; . as $needle | $comments[0].body | contains($needle))' > /dev/null \
                || fail "comment body lacks one of $(printf '%s\n' "$@" | jq -Rsc .): $(jq -sc . "$STUB_STATE/comments.jsonl")"
            }
            # expect_comment_body <file>: the row's one comment body is
            # exactly <file>.
            expect_comment_body() {
              jq -se --rawfile expected "$1" '.[0].body == $expected' "$STUB_STATE/comments.jsonl" > /dev/null \
                || fail "comment body $(jq -sc '.[0].body' "$STUB_STATE/comments.jsonl"), expected $(jq -Rsc . "$1")"
            }
            # links <tier> <obs> <kind...>: the Evidence cell of the fixtures'
            # failed attempt linking <kind...> (screenshot, video, context,
            # trace) of the bundle at <tier>/v1/<obs>/. The trace opens in
            # trace.playwright.dev with the Worker URL percent-encoded here
            # by hand, independently of the publisher's encoder.
            links() {
              local tier=$1 obs=$2 base kind cell=""
              shift 2
              base="${evidenceOrigin}/$tier/v1/$obs/"
              for kind in "$@"; do
                [ -z "$cell" ] || cell+=" · "
                case $kind in
                  screenshot) cell+="[screenshot](''${base}${screenshot})" ;;
                  video) cell+="[video](''${base}${video})" ;;
                  context) cell+="[context](''${base}${errorContext})" ;;
                  trace) cell+="[trace](https://trace.playwright.dev/?trace=https%3A%2F%2Fevidence.vanixiets.net%2Fvanixiets%2Fbrowser-evidence%2F$tier%2Fv1%2F$obs%2Ftest-results%2Freader-journey-chromium%2Ftrace.zip)" ;;
                esac
              done
              echo "$cell"
            }
            # failed_block <summary> <row...>: the collapsed failed-attempt
            # table under <summary>.
            failed_block() {
              local summary=$1
              shift
              printf '%s\n' \
                "<details><summary>$summary</summary>" \
                "" \
                "| Test | Browser | Attempt | Kind | Evidence |" \
                "|---|---|---|---|---|" \
                "$@" \
                "" \
                "</details>"
            }
            # failed_row <test> <browser> <attempt> <evidence>: the row of
            # one product failure.
            failed_row() {
              echo "| \`$1\` | $2 | $3 | product | $4 |"
            }
            # failed_table <test> <evidence>: the failed-attempt table of the
            # fixtures' one failed attempt (chromium, attempt 1 of 1, product).
            failed_table() {
              failed_block "1 failed attempt: \`$1\` in chromium 1/1" "$(failed_row "$1" chromium 1 "$2")"
            }
            # affected_comment <verdict> <build line> <url> <evidence block>:
            # the exact affected comment on the bundle at <url>, into
            # $TMPDIR/expected-comment.md.
            affected_comment() {
              printf '%s\n' \
                "### Browser evidence: $1" \
                "" \
                "This pull request changes the docs site's browser evidence." \
                "" \
                "$2" \
                "" \
                "$4" \
                "" \
                "Receipt: [receipt.json](''${3}receipt.json)" \
                "" \
                'No report identical to this one has been published from `main` in the last 90 days, so it is shown here.' \
                "" \
                "Evidence kept 30 days." > "$TMPDIR/expected-comment.md"
            }
            # marker_key <pr>: the pull request's marker object.
            marker_key() {
              echo "$ttl30/pr/$1.json"
            }
            # marker <pr> <state> <obs> <build> <rev> [<head>]: a marker's exact
            # bytes; <head> defaults to <rev> (a fresh build of the head), and
            # an empty <obs> is null (a build that produced no report).
            marker() {
              jq -nc --argjson pr "$1" --arg state "$2" --arg obs "$3" --argjson build "$4" --arg rev "$5" \
                --arg head "''${6:-$5}" \
                '{schemaVersion: 1, pr: $pr, state: $state, obs: (if $obs == "" then null else $obs end),
                  build: $build, rev: $rev, head: $head}'
            }
            expect_marker() {
              local key
              key="$objects/$(marker_key "$1")"
              marker "$@" | cmp -s - "$key" \
                || fail "marker $(cat "$key" 2> /dev/null || echo absent), expected $(marker "$@")"
            }
            expect_no_marker() {
              [ ! -e "$objects/$(marker_key "$1")" ] || fail "marker #$1 exists: $(cat "$objects/$(marker_key "$1")")"
            }
            # seed <key>: stores stdin as object <key>, as an earlier run (or
            # a corruption) would have left it.
            seed() {
              mkdir -p "$(dirname "$objects/$1")"
              cat > "$objects/$1"
            }
            # client <method> <scope> <prefix> <key>: the status of one request
            # signed with a credential minted here, not by the publisher.
            client() {
              CLIENT_PARENT_SECRET=${parentSecret} CLIENT_ACCOUNT_ID=${accountId} CLIENT_ACCESS_KEY_ID=${accessKeyId} \
                python3 ${client} "$1" "$PUBLISH_EVIDENCE_S3_ENDPOINT/sciexp/$4" "$2" "$3"
            }

            # pr-credential-confinement, the stub's half: credentials minted
            # as the publisher mints its own. The read-only one reads ttl-90d
            # but can neither write nor delete there; the ttl-30d read-write
            # one writes and deletes ttl-30d and nothing outside it.
            name=pr-credential-confinement
            echo "--- $name (stub)"
            reset
            control=v1/0000000000000000000000000000000c/receipt.json
            statuses="$(
              client HEAD object-read-only "$ttl90/" "$ttl90/$control"
              client PUT object-read-only "$ttl90/" "$ttl90/$control"
              client DELETE object-read-only "$ttl90/" "$ttl90/$control"
              client PUT object-read-write "$ttl30/" "$ttl90/$control"
              client DELETE object-read-write "$ttl30/" "$ttl90/$control"
              client PUT object-read-write "$ttl30/" "$ttl30/$control"
              client DELETE object-read-write "$ttl30/" "$ttl30/$control"
            )"
            [ "$statuses" = "$(printf '%s\n' 404 403 403 403 403 200 204)" ] \
              || fail "statuses $(jq -Rsc . <<< "$statuses")"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/$control")" \
              "$(req PUT 403 ro "$ttl90/$control" application/octet-stream)" \
              "$(req DELETE 403 ro "$ttl90/$control")" \
              "$(req PUT 403 rw30 "$ttl90/$control" application/octet-stream)" \
              "$(req DELETE 403 rw30 "$ttl90/$control")" \
              "$(req PUT 200 rw30 "$ttl30/$control" application/octet-stream)" \
              "$(req DELETE 204 rw30 "$ttl30/$control")"
            jq -se '[.[].refused] == [null, "read-only scope", "read-only scope",
                "outside the token paths", "outside the token paths", null, null]' "$STUB_STATE/s3.jsonl" > /dev/null \
              || fail "refusals $(jq -sc '[.[].refused]' "$STUB_STATE/s3.jsonl")"
            [ -z "$(find "$objects" -type f -print -quit)" ] || fail "the controls left objects: $(find "$objects" -type f)"

            # 1 main-upload: main --rev resolves the newest build of exactly
            # that commit (the API filters by prefix) and uploads to ttl-90d
            # with a ttl-90d credential, receipt last, without a comment.
            jq -n '{items: [
                {number: 45, commit_sha: "${mainRev}ff", status: "succeeded"},
                {number: 44, commit_sha: "${mainRev}", status: "succeeded"},
                {number: 43, commit_sha: "${mainRev}", status: "failed"}
              ], page: 1, has_next: false}' > "$STUB_STATE/commits/${mainRev}.json"
            build 44 succeeded ${mainRev} "[$(report succeeded ${reports.passing})]"
            build 43 failed ${mainRev} "[$(report succeeded ${reports.failing})]"
            unset NIXBOT_EVENT_KIND NIXBOT_EVENT_JSON
            run main-upload main --rev ${mainRev} --upload
            p90=$ttl90/v1/$p_obs
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded ${evidenceOrigin}/ttl-90d/v1/$p_obs/" \
              "PUBLISH-EVIDENCE: published (report $p_obs, passed=true)"
            jq -se '.[0:2] == [
                {method: "GET", path: "/api/repos/github/cameronraysmith/vanixiets/builds?commit=${mainRev}"},
                {method: "GET", path: "/api/repos/github/cameronraysmith/vanixiets/builds/44"}
              ] and all(.[2:][]; .path | startswith("/s3/sciexp/"))' "$STUB_STATE/requests.jsonl" > /dev/null \
              || fail "requests $(jq -sc . "$STUB_STATE/requests.jsonl")"
            expect_s3 "$(upload rw90 "$p90" "''${bundle[@]}")"
            expect_bundle "$objects/$p90" ${reports.passing} "''${bundle[@]}"
            expect_receipt "$objects/$p90/receipt.json" ${reports.passing} true "$passing_counts" \
              "$(destination ttl-90d "$p_obs")" "''${bundle[@]}"
            expect_no_comment
            [ -z "$(find "$objects/$ttl30" -type f -print -quit 2> /dev/null)" ] || fail "main wrote under ttl-30d"
            cp -a "$objects" "$TMPDIR/objects.main"

            # 2 main-repeat-other-build: another main build at another rev
            # with the same report reads the receipt and writes nothing.
            jq -n '{items: [{number: 46, commit_sha: "${mainRev2}", status: "succeeded"}], page: 1, has_next: false}' \
              > "$STUB_STATE/commits/${mainRev2}.json"
            build 46 succeeded ${mainRev2} "[$(report succeeded ${reports.passing})]"
            run main-repeat-other-build main --rev ${mainRev2} --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unchanged (report $p_obs, passed=true)"
            expect_api \
              '{"method": "GET", "path": "/api/repos/github/cameronraysmith/vanixiets/builds?commit=${mainRev2}"}' \
              "$(api_build 46)"
            expect_s3 "$(req GET 200 rw90 "$p90/receipt.json")"
            expect_no_comment
            diff -r "$TMPDIR/objects.main" "$objects" || fail "another build of the report changed the bucket"

            # main-reused-tree: no build of the commit itself (a batch that
            # reused its pull request's build), so the build is the newest
            # non-cancelled one of the commit's tree, paging past builds of
            # other trees, as nixbot selects the build it reuses.
            jq -n '{commit: {tree: {sha: "${batchTree}"}}}' > "$STUB_STATE/trees/${batchRev}.json"
            jq -n '{items: [{number: 60, commit_sha: "${mainRev2}", tree_hash: "${unbuiltTree}", status: "succeeded"}], page: 1, has_next: true}' \
              > "$STUB_STATE/pages/1.json"
            jq -n '{items: [
                {number: 59, commit_sha: "${prRev}", tree_hash: "${batchTree}", status: "cancelled"},
                {number: 58, commit_sha: "${prRev}", tree_hash: "${batchTree}", status: "succeeded"},
                {number: 57, commit_sha: "${prRev}", tree_hash: "${batchTree}", status: "succeeded"}
              ], page: 2, has_next: false}' > "$STUB_STATE/pages/2.json"
            build 58 succeeded ${prRev} "[$(report succeeded ${reports.passing})]" ${batchTree}
            run main-reused-tree main --rev ${batchRev} --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unchanged (report $p_obs, passed=true)"
            expect_api \
              '{"method": "GET", "path": "/api/repos/github/cameronraysmith/vanixiets/builds?commit=${batchRev}"}' \
              '{"method": "GET", "path": "/github/repos/cameronraysmith/vanixiets/commits/${batchRev}"}' \
              '{"method": "GET", "path": "/api/repos/github/cameronraysmith/vanixiets/builds?page=1"}' \
              '{"method": "GET", "path": "/api/repos/github/cameronraysmith/vanixiets/builds?page=2"}' \
              "$(api_build 58)"
            diff -r "$TMPDIR/objects.main" "$objects" || fail "the reused build of the same report changed the bucket"

            # main-reused-tree-mismatch: a listed build whose own record names
            # another tree is refused, as a build of another commit is.
            jq -n '{items: [{number: 61, commit_sha: "${prRev}", tree_hash: "${batchTree}", status: "succeeded"}], page: 1, has_next: false}' \
              > "$STUB_STATE/pages/1.json"
            build 61 succeeded ${prRev} "[$(report succeeded ${reports.passing})]" ${unbuiltTree}
            run main-reused-tree-mismatch main --rev ${batchRev} --upload
            expect_status 1
            expect_line "error: evidence rejected: nixbot build 61 is {\"number\":61,\"tree\":\"${unbuiltTree}\"}, not build 61 of --rev, 61 at ${batchTree}"
            expect_s3

            jq -n '{commit: {tree: {sha: "${unbuiltTree}"}}}' > "$STUB_STATE/trees/${otherRev}.json"
            run main-no-build main --rev ${otherRev} --upload
            expect_status 1
            expect_line "error: evidence unavailable: nixbot has no build of ${otherRev}, nor of its tree ${unbuiltTree} in the newest 4 pages of builds"
            expect_s3

            run main-no-tree main --rev ${affectedRev} --upload
            expect_status 1
            expect_line "error: evidence unavailable: cannot read the tree of ${affectedRev} from $PUBLISH_EVIDENCE_GITHUB_API_URL/repos/cameronraysmith/vanixiets/commits/${affectedRev}"
            expect_s3

            api_url=$NIXBOT_API_URL
            unset NIXBOT_API_URL
            run main-no-api-url main --rev ${mainRev} --upload
            export NIXBOT_API_URL=$api_url
            expect_status 1
            expect_line "error: NIXBOT_API_URL is not set: main resolves the build of --rev through nixbot's build API, which nixbot exposes to an effect only with its task token"
            expect_build_requests none

            # failed-attr-main: main mode never declines; a failed report of
            # --rev's build is unavailable evidence.
            jq -n '{items: [{number: 74, commit_sha: "${failedMainRev}", status: "failed"}], page: 1, has_next: false}' \
              > "$STUB_STATE/commits/${failedMainRev}.json"
            build 74 failed ${failedMainRev} "[$(report failed ${reports.passing})]"
            run failed-attr-main main --rev ${failedMainRev} --upload
            expect_status 1
            expect_lines
            expect_line "error: evidence unavailable: nixbot build 74 attribute ${reportAttr} is \"failed\""
            expect_s3
            expect_no_comment

            run main-missing-rev main --upload
            expect_status 2
            expect_line "error: main requires --rev"
            expect_build_requests none
            export NIXBOT_EVENT_KIND=build_finished NIXBOT_EVENT_JSON=$TMPDIR/event.json

            run rev-outside-main event --rev ${mainRev} --upload
            expect_status 2
            expect_line "error: --rev is only valid for main"
            expect_build_requests none

            # 3 pr-unaffected: main already published this report, so the
            # read-only probe finds it; nothing is uploaded, and without a
            # marker no comment was ever posted, so none is.
            build 50 succeeded ${prRev} "[$(report succeeded ${reports.passing})]"
            event 50 succeeded ${prRev} 7
            run pr-unaffected event --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)"
            expect_api "$(api_build 50)"
            expect_s3 "$(req HEAD 200 ro "$p90/receipt.json")" "$(req GET 404 rw30 "$(marker_key 7)")"
            expect_no_comment
            expect_no_marker 7
            diff -r "$TMPDIR/objects.main" "$objects" || fail "an unaffected build changed the bucket"

            # 4 pr-affected: no baseline, so ttl-30d with the ttl-30d
            # credential, receipt last, one comment linking the Worker URLs,
            # then the marker `current`.
            build 51 failed ${affectedRev} "[$(report succeeded ${reports.failing})]"
            event 51 failed ${affectedRev} 7
            run pr-affected event --upload
            f30=$ttl30/v1/$f_obs
            f_url="${evidenceOrigin}/ttl-30d/v1/$f_obs/"
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $f_url" \
              "PUBLISH-EVIDENCE: published (report $f_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #7"
            expect_api "$(api_build 51)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" \
              "$(upload rw30 "$f30" "''${bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 7)" application/json)"
            expect_bundle "$objects/$f30" ${reports.failing} "''${bundle[@]}"
            expect_receipt "$objects/$f30/receipt.json" ${reports.failing} false "$failing_counts" \
              "$(destination ttl-30d "$f_obs")" "''${bundle[@]}"
            expect_comments 1
            # The exact body: the failed attempt's row links all four files.
            affected_comment failed \
              "[build 51](https://nixbot.example/builds/51) at \`${lib.substring 0 12 affectedRev}\`: $((tests - 1)) expected, 1 unexpected, 0 flaky, 0 skipped." \
              "$f_url" \
              "$(failed_table ${lib.escapeShellArg testName} "$(links ttl-30d "$f_obs" screenshot video context trace)")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 7 current "$f_obs" 51 ${affectedRev}
            cp -a "$objects" "$TMPDIR/objects.affected"
            cp "$STUB_STATE/comments.jsonl" "$TMPDIR/comments.affected"

            # 5 pr-affected-retry: the same build again finds its receipt,
            # writes no evidence, upserts the same comment and rewrites the
            # same marker bytes.
            run pr-affected-retry event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $f_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #7"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" \
              "$(req GET 200 rw30 "$f30/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 7)" application/json)"
            expect_comments 1
            cmp "$TMPDIR/comments.affected" "$STUB_STATE/comments.jsonl" || fail "the retry's comment differs"
            expect_marker 7 current "$f_obs" 51 ${affectedRev}
            diff -r "$TMPDIR/objects.affected" "$objects" || fail "the retry changed the bucket"

            # 6 pr-second-build-same-report: a new build of the same report
            # writes no new objects; its comment and marker name the build.
            build 52 failed ${laterRev} "[$(report succeeded ${reports.failing})]"
            event 52 failed ${laterRev} 7
            run pr-second-build-same-report event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $f_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #7"
            expect_api "$(api_build 52)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" \
              "$(req GET 200 rw30 "$f30/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 7)" application/json)"
            expect_comments 1
            expect_comment_has \
              "[build 52](https://nixbot.example/builds/52) at \`${lib.substring 0 12 laterRev}\`" \
              "[receipt.json](''${f_url}receipt.json)"
            expect_marker 7 current "$f_obs" 52 ${laterRev}
            diff -r -x pr "$TMPDIR/objects.affected" "$objects" || fail "a later build of the report wrote new objects"
            cmp "$TMPDIR/objects.affected/$f30/receipt.json" "$objects/$f30/receipt.json" || fail "the receipt changed"
            cp -a "$objects" "$TMPDIR/objects.later"

            # A refused comment fails the run after the (unchanged) upload,
            # and the marker is not advanced.
            NIXBOT_API_TOKEN=not-the-task-token
            run pr-comment-refused event --upload
            NIXBOT_API_TOKEN=${taskToken}
            expect_status 1
            expect_lines "PUBLISH-EVIDENCE: unchanged (report $f_obs, passed=false)"
            expect_line "error: comment on #7 failed: HTTP 401"
            expect_s3 "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" "$(req GET 200 rw30 "$f30/receipt.json")"
            diff -r "$TMPDIR/objects.later" "$objects" || fail "a refused comment changed the bucket"

            # A different receipt at the report's key (a corruption, or
            # another schema) conflicts and writes nothing.
            jq '.schemaVersion = 2' "$TMPDIR/objects.later/$f30/receipt.json" | seed "$f30/receipt.json"
            run pr-receipt-conflict event --upload
            cp "$TMPDIR/objects.later/$f30/receipt.json" "$objects/$f30/receipt.json"
            expect_status 1
            expect_lines
            expect_line "error: conflict: sciexp/$f30/receipt.json holds a different receipt than this publication's; refusing to overwrite it"
            expect_s3 "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" "$(req GET 200 rw30 "$f30/receipt.json")"
            expect_no_comment
            diff -r "$TMPDIR/objects.later" "$objects" || fail "the conflict changed the bucket"

            # 11 pr-probe-500: a baseline probe that is neither 200 nor 404
            # names its key; nothing is uploaded or commented.
            echo "HEAD $ttl90/v1/$f_obs/receipt.json" > "$STUB_STATE/fail"
            run pr-probe-500 event --upload
            rm "$STUB_STATE/fail"
            expect_status 1
            expect_lines
            expect_line "error: baseline probe failed: HEAD sciexp/$ttl90/v1/$f_obs/receipt.json returned HTTP 500"
            expect_api "$(api_build 52)"
            expect_s3 "$(req HEAD 500 ro "$ttl90/v1/$f_obs/receipt.json")"
            expect_no_comment
            diff -r "$TMPDIR/objects.later" "$objects" || fail "a failed probe changed the bucket"

            # Reverted to main's report with a current marker but no task
            # token: noted, and the marker stays current.
            build 53 succeeded ${revertedRev} "[$(report succeeded ${reports.passing})]"
            event 53 succeeded ${revertedRev} 7
            unset NIXBOT_API_TOKEN
            run pr-reverted-no-token event --upload
            export NIXBOT_API_TOKEN=${taskToken}
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)" \
              "PUBLISH-EVIDENCE: no comment on #7: NIXBOT_API_TOKEN is not set"
            expect_s3 "$(req HEAD 200 ro "$p90/receipt.json")" "$(req GET 200 rw30 "$(marker_key 7)")"
            expect_no_comment
            diff -r "$TMPDIR/objects.later" "$objects" || fail "a run without a token changed the bucket"

            # 7 pr-reverted: the current comment is superseded once, without
            # links, and the marker records it; a further run does nothing.
            run pr-reverted event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)" \
              "PUBLISH-EVIDENCE: superseded #7"
            expect_api "$(api_build 53)" "$api_comment"
            expect_s3 \
              "$(req HEAD 200 ro "$p90/receipt.json")" \
              "$(req GET 200 rw30 "$(marker_key 7)")" \
              "$(req PUT 200 rw30 "$(marker_key 7)" application/json)"
            expect_comments 1
            printf '### Browser evidence: superseded\n\nThe latest build of this pull request produces the same docs report as `main` (report `%s`), so the evidence previously linked here no longer describes a change. Build 53, rev `%s`.\n' \
              "$p_obs" ${lib.substring 0 12 revertedRev} > "$TMPDIR/superseded.md"
            jq -se --rawfile expected "$TMPDIR/superseded.md" '.[0].body == $expected' "$STUB_STATE/comments.jsonl" > /dev/null \
              || fail "superseded body $(jq -sc '.[0].body' "$STUB_STATE/comments.jsonl"), expected $(jq -Rsc . "$TMPDIR/superseded.md")"
            expect_marker 7 superseded "$p_obs" 53 ${revertedRev}
            diff -r -x pr "$TMPDIR/objects.later" "$objects" || fail "superseding wrote evidence objects"
            cp -a "$objects" "$TMPDIR/objects.superseded"

            run pr-reverted-again event --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)"
            expect_s3 "$(req HEAD 200 ro "$p90/receipt.json")" "$(req GET 200 rw30 "$(marker_key 7)")"
            expect_no_comment
            diff -r "$TMPDIR/objects.superseded" "$objects" || fail "a superseded marker changed again"

            # A marker the publisher did not write fails the run untouched.
            build 54 succeeded ${revertedRev} "[$(report succeeded ${reports.passing})]"
            event 54 succeeded ${revertedRev} 8
            echo '{"schemaVersion":1,"pr":8,"state":"stale"}' | seed "$(marker_key 8)"
            cp -a "$objects" "$TMPDIR/objects.malformed"
            run pr-marker-malformed event --upload
            expect_status 1
            grep -q '^error: ' "$output" || fail "no error line"
            grep -qE '^PUBLISH-EVIDENCE: (superseded|commented|published|uploaded)' "$output" && fail "acted on a malformed marker"
            expect_s3 "$(req HEAD 200 ro "$p90/receipt.json")" "$(req GET 200 rw30 "$(marker_key 8)")"
            expect_no_comment
            diff -r "$TMPDIR/objects.malformed" "$objects" || fail "a malformed marker changed the bucket"

            # --- no report on a pull request (pull request 14, whose
            # comment is current for build 51's failing report).
            marker 14 current "$f_obs" 51 ${affectedRev} | seed "$(marker_key 14)"
            cp -a "$objects" "$TMPDIR/objects.no-report"

            # pr-no-report: a later build of the pull request failed before
            # its report, so the current comment no longer describes the pull
            # request: superseded once, naming both revs, with a null obs.
            build 80 failed ${laterRev} "[$other, $(report dependency_failed ${reports.passing})]"
            event 80 failed ${laterRev} 14
            run pr-no-report event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: no report (build 80: dependency_failed)" \
              "PUBLISH-EVIDENCE: superseded #14"
            expect_api "$(api_build 80)" "$api_comment"
            expect_s3 \
              "$(req GET 200 rw30 "$(marker_key 14)")" \
              "$(req PUT 200 rw30 "$(marker_key 14)" application/json)"
            expect_comments 1
            printf '### Browser evidence: superseded\n\nBuild 80 of this pull request, rev `%s`, failed before producing the docs report (`dependency_failed`), so the evidence previously linked here (rev `%s`) no longer describes this pull request.\n' \
              ${lib.substring 0 12 laterRev} ${lib.substring 0 12 affectedRev} > "$TMPDIR/expected-comment.md"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 14 superseded "" 80 ${laterRev}
            diff -r -x pr "$TMPDIR/objects.no-report" "$objects" || fail "a declined run wrote evidence objects"
            cp -a "$objects" "$TMPDIR/objects.no-report-superseded"

            # pr-no-report-again: the superseded marker is parsed and left.
            run pr-no-report-again event --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: no report (build 80: dependency_failed)"
            expect_api "$(api_build 80)"
            expect_s3 "$(req GET 200 rw30 "$(marker_key 14)")"
            expect_no_comment
            diff -r "$TMPDIR/objects.no-report-superseded" "$objects" || fail "a second decline changed the bucket"

            # pr-after-no-report-unaffected: an unaffected run parses the
            # null-obs superseded marker and stays silent.
            build 81 succeeded ${revertedRev} "[$(report succeeded ${reports.passing})]"
            event 81 succeeded ${revertedRev} 14
            run pr-after-no-report-unaffected event --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)"
            expect_api "$(api_build 81)"
            expect_s3 "$(req HEAD 200 ro "$p90/receipt.json")" "$(req GET 200 rw30 "$(marker_key 14)")"
            expect_no_comment
            diff -r "$TMPDIR/objects.no-report-superseded" "$objects" || fail "an unaffected run changed the bucket"

            # pr-after-no-report-affected: an affected build comments again
            # and replaces the null-obs marker with a current one.
            build 82 failed ${affectedRev} "[$(report succeeded ${reports.failing})]"
            event 82 failed ${affectedRev} 14
            run pr-after-no-report-affected event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $f_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #14"
            expect_api "$(api_build 82)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$f_obs/receipt.json")" \
              "$(req GET 200 rw30 "$f30/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 14)" application/json)"
            expect_comments 1
            expect_comment_has "[build 82](https://nixbot.example/builds/82) at \`${lib.substring 0 12 affectedRev}\`"
            expect_marker 14 current "$f_obs" 82 ${affectedRev}
            diff -r -x pr "$TMPDIR/objects.no-report" "$objects" || fail "a later build of the report wrote new objects"

            # pr-no-report-silent: a pull request without a marker never had
            # a comment, so its declined build stays silent.
            eval_failed_build 83 failed ${laterRev}
            event 83 failed ${laterRev} 15
            run pr-no-report-silent event --upload
            expect_status 0
            expect_lines "PUBLISH-EVIDENCE: no report (build 83: evaluation failed)"
            expect_api "$(api_build 83)"
            expect_s3 "$(req GET 404 rw30 "$(marker_key 15)")"
            expect_no_comment
            expect_no_marker 15

            # --- one run per settled pull request build, on pull request 9,
            # then the unknown-extension, sanitised-name and summary rows on
            # pull requests 10 to 13, against main's bucket (only main's
            # ttl-90d objects), set aside and restored around these rows.
            mv "$objects" "$TMPDIR/objects.v3"
            cp -a "$TMPDIR/objects.main" "$objects"
            NIXBOT_EVENT_KIND=pull_request
            s30=$ttl30/v1/$s_obs
            s_url="${evidenceOrigin}/ttl-30d/v1/$s_obs/"
            # steady_comment <build line>: the exact affected comment on the
            # steady report, which has no failed attempt.
            steady_comment() {
              affected_comment passed "$1" "$s_url" "No failed attempts."
            }

            # 1 pr-event-pull-request-kind: the pull_request event of a
            # succeeded build with a report main has not published behaves
            # as pr-affected: ttl-30d upload, receipt last, one comment,
            # then the marker `current`.
            build 55 succeeded ${affectedRev} "[$(report succeeded ${reports.steady})]"
            event 55 succeeded ${affectedRev} 9
            run pr-event-pull-request-kind event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $s_url" \
              "PUBLISH-EVIDENCE: published (report $s_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #9"
            expect_api "$(api_build 55)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$s_obs/receipt.json")" \
              "$(upload rw30 "$s30" "''${steady_bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 9)" application/json)"
            expect_bundle "$objects/$s30" ${reports.steady} "''${steady_bundle[@]}"
            expect_receipt "$objects/$s30/receipt.json" ${reports.steady} true "$steady_counts" \
              "$(destination ttl-30d "$s_obs")" "''${steady_bundle[@]}"
            expect_comments 1
            steady_comment "[build 55](https://nixbot.example/builds/55) at \`${lib.substring 0 12 affectedRev}\`: $tests expected, 0 unexpected, 0 flaky, 0 skipped."
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 9 current "$s_obs" 55 ${affectedRev} ${affectedRev}
            cp -a "$objects" "$TMPDIR/objects.pull-request"

            # 2 pr-reused-head: a new head with the same tree reuses build
            # 55, so the event's build rev is not the head. Nothing new is
            # written; the comment names both revs and the marker the head.
            event 55 succeeded ${affectedRev} 9 ${reusedHeadRev}
            run pr-reused-head event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $s_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #9"
            expect_api "$(api_build 55)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$s_obs/receipt.json")" \
              "$(req GET 200 rw30 "$s30/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 9)" application/json)"
            expect_comments 1
            steady_comment "[build 55](https://nixbot.example/builds/55) at \`${lib.substring 0 12 affectedRev}\` (reused for head \`${
              lib.substring 0 12 reusedHeadRev
            }\`, same tree): $tests expected, 0 unexpected, 0 flaky, 0 skipped."
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 9 current "$s_obs" 55 ${affectedRev} ${reusedHeadRev}
            diff -r -x pr "$TMPDIR/objects.pull-request" "$objects" || fail "a reused build wrote evidence objects"

            # 3 pr-reused-head-reverted-to-main: the head reverts to a tree
            # an earlier build (57) produced main's report from; the reused
            # build supersedes the current comment, and the marker records
            # the head.
            build 57 succeeded ${prRev} "[$(report succeeded ${reports.passing})]"
            event 57 succeeded ${prRev} 9 ${revertedHeadRev}
            run pr-reused-head-reverted-to-main event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unaffected (report $p_obs already published from main)" \
              "PUBLISH-EVIDENCE: superseded #9"
            expect_api "$(api_build 57)" "$api_comment"
            expect_s3 \
              "$(req HEAD 200 ro "$p90/receipt.json")" \
              "$(req GET 200 rw30 "$(marker_key 9)")" \
              "$(req PUT 200 rw30 "$(marker_key 9)" application/json)"
            expect_comments 1
            printf '### Browser evidence: superseded\n\nThe latest build of this pull request produces the same docs report as `main` (report `%s`), so the evidence previously linked here no longer describes a change. Build 57, rev `%s`.\n' \
              "$p_obs" ${lib.substring 0 12 prRev} > "$TMPDIR/expected-comment.md"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 9 superseded "$p_obs" 57 ${prRev} ${revertedHeadRev}
            diff -r -x pr "$TMPDIR/objects.pull-request" "$objects" || fail "superseding wrote evidence objects"

            # Failed builds below settle as build_finished events.
            NIXBOT_EVENT_KIND=build_finished

            # 4 pr-unknown-extension: the attempt's notes.txt is neither
            # uploaded, listed nor linked; its row links only the screenshot
            # and trace it has.
            u_obs="$(obs ${reports.unknown-extension})"
            u30=$ttl30/v1/$u_obs
            u_url="${evidenceOrigin}/ttl-30d/v1/$u_obs/"
            build 70 failed ${affectedRev} "[$(report succeeded ${reports.unknown-extension})]"
            event 70 failed ${affectedRev} 10
            run pr-unknown-extension event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $u_url" \
              "PUBLISH-EVIDENCE: published (report $u_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #10"
            expect_api "$(api_build 70)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$u_obs/receipt.json")" \
              "$(upload rw30 "$u30" "''${unknown_bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 10)" application/json)"
            expect_bundle "$objects/$u30" ${reports.unknown-extension} "''${unknown_bundle[@]}"
            expect_receipt "$objects/$u30/receipt.json" ${reports.unknown-extension} false "$failing_counts" \
              "$(destination ttl-30d "$u_obs")" "''${unknown_bundle[@]}"
            expect_comments 1
            affected_comment failed \
              "[build 70](https://nixbot.example/builds/70) at \`${lib.substring 0 12 affectedRev}\`: $((tests - 1)) expected, 1 unexpected, 0 flaky, 0 skipped." \
              "$u_url" \
              "$(failed_table ${lib.escapeShellArg testName} "$(links ttl-30d "$u_obs" screenshot trace)")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 10 current "$u_obs" 70 ${affectedRev}

            # 5 pr-sanitised-test-name: the failing test is named
            # ${unsafeTestName}; its cell drops the backticks and escapes
            # the `|`, so the name stays one code span in one table cell,
            # and the summary drops the backticks.
            z_obs="$(obs ${reports.sanitised})"
            z30=$ttl30/v1/$z_obs
            z_url="${evidenceOrigin}/ttl-30d/v1/$z_obs/"
            build 71 failed ${affectedRev} "[$(report succeeded ${reports.sanitised})]"
            event 71 failed ${affectedRev} 11
            publisher=${sanitisedPublisher}
            run pr-sanitised-test-name event --upload
            publisher=${publishEvidenceProgram}
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $z_url" \
              "PUBLISH-EVIDENCE: published (report $z_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #11"
            expect_api "$(api_build 71)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$z_obs/receipt.json")" \
              "$(upload rw30 "$z30" "''${bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 11)" application/json)"
            expect_bundle "$objects/$z30" ${reports.sanitised} "''${bundle[@]}"
            expect_receipt "$objects/$z30/receipt.json" ${reports.sanitised} false "$failing_counts" \
              "$(destination ttl-30d "$z_obs")" "''${bundle[@]}"
            expect_comments 1
            affected_comment failed \
              "[build 71](https://nixbot.example/builds/71) at \`${lib.substring 0 12 affectedRev}\`: $((tests - 1)) expected, 1 unexpected, 0 flaky, 0 skipped." \
              "$z_url" \
              "$(failed_block '1 failed attempt: `reader finds a | b path` in chromium 1/1' \
                "$(failed_row 'reader finds a \| b path' chromium 1 "$(links ttl-30d "$z_obs" screenshot video context trace)")")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 11 current "$z_obs" 71 ${affectedRev}

            # pr-summary-cap: four tests fail in every browser; the summary
            # counts all twelve attempts but names the first three tests, in
            # report order, then the one more; the table lists every attempt.
            c_obs="$(obs ${reports.cap})"
            c30=$ttl30/v1/$c_obs
            c_url="${evidenceOrigin}/ttl-30d/v1/$c_obs/"
            build 72 failed ${affectedRev} "[$(report succeeded ${reports.cap})]"
            event 72 failed ${affectedRev} 12
            run pr-summary-cap event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $c_url" \
              "PUBLISH-EVIDENCE: published (report $c_obs, passed=false)" \
              "PUBLISH-EVIDENCE: commented #12"
            expect_api "$(api_build 72)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$c_obs/receipt.json")" \
              "$(upload rw30 "$c30" "''${bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 12)" application/json)"
            expect_bundle "$objects/$c30" ${reports.cap} "''${bundle[@]}"
            expect_receipt "$objects/$c30/receipt.json" ${reports.cap} false \
              "{\"expected\": $((tests - 12)), \"unexpected\": 12, \"skipped\": 0, \"flaky\": 0}" \
              "$(destination ttl-30d "$c_obs")" "''${bundle[@]}"
            expect_comments 1
            c_links="$(links ttl-30d "$c_obs" screenshot video context trace)"
            c_rows=()
            for project in chromium firefox webkit; do
              for test in "has correct title and heading" "has accessible links" \
                "navigates to getting started guide" "is responsive on mobile"; do
                c_rows+=("$(failed_row "$test" "$project" 1 "$c_links")")
              done
            done
            affected_comment failed \
              "[build 72](https://nixbot.example/builds/72) at \`${lib.substring 0 12 affectedRev}\`: $((tests - 12)) expected, 12 unexpected, 0 flaky, 0 skipped." \
              "$c_url" \
              "$(failed_block "12 failed attempts: \`has correct title and heading\` in chromium 1/1, firefox 1/1, webkit 1/1; \`has accessible links\` in chromium 1/1, firefox 1/1, webkit 1/1; \`navigates to getting started guide\` in chromium 1/1, firefox 1/1, webkit 1/1; +1 more tests" \
                "''${c_rows[@]}")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 12 current "$c_obs" 72 ${affectedRev}

            # pr-summary-recovered: a failed attempt the retry recovered
            # is still evidence; the summary counts it out of its project's
            # two attempts, and the table lists only the failed attempt.
            NIXBOT_EVENT_KIND=pull_request
            r_obs="$(obs ${reports.recovered})"
            r30=$ttl30/v1/$r_obs
            r_url="${evidenceOrigin}/ttl-30d/v1/$r_obs/"
            build 73 succeeded ${affectedRev} "[$(report succeeded ${reports.recovered})]"
            event 73 succeeded ${affectedRev} 13
            run pr-summary-recovered event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $r_url" \
              "PUBLISH-EVIDENCE: published (report $r_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #13"
            expect_api "$(api_build 73)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$r_obs/receipt.json")" \
              "$(upload rw30 "$r30" "''${bundle[@]}")" \
              "$(req PUT 200 rw30 "$(marker_key 13)" application/json)"
            expect_bundle "$objects/$r30" ${reports.recovered} "''${bundle[@]}"
            expect_receipt "$objects/$r30/receipt.json" ${reports.recovered} true "$passing_counts" \
              "$(destination ttl-30d "$r_obs")" "''${bundle[@]}"
            expect_comments 1
            affected_comment passed \
              "[build 73](https://nixbot.example/builds/73) at \`${lib.substring 0 12 affectedRev}\`: $((tests - 1)) expected, 0 unexpected, 1 flaky, 0 skipped." \
              "$r_url" \
              "$(failed_block "1 failed attempt: \`${testName}\` in chromium 1/2" \
                "$(failed_row ${lib.escapeShellArg testName} chromium 1 "$(links ttl-30d "$r_obs" screenshot video context trace)")")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_marker 13 current "$r_obs" 73 ${affectedRev}

            # --- rendered views, on pull requests 16 to 19 (see the header).
            v_obs="$(obs ${reports.views})"
            v30=$ttl30/v1/$v_obs
            v_url="${evidenceOrigin}/ttl-30d/v1/$v_obs/"
            bv_obs="$(obs ${reports.base-views})"
            bv90=$ttl90/v1/$bv_obs
            views_bundle=(playwright-report/completion.json run.json ${headFleet} ${headNetwork})
            base_views_bundle=(playwright-report/completion.json run.json ${baseFleet})
            api_github() {
              jq -nc --arg path "/github/repos/cameronraysmith/vanixiets/$1" '{method: "GET", path: $path}'
            }
            api_commit() {
              jq -nc --arg path "/api/repos/github/cameronraysmith/vanixiets/builds?commit=$1" '{method: "GET", path: $path}'
            }
            # views_line <build> <rev>: the build line of the views report.
            views_line() {
              echo "[build $1](https://nixbot.example/builds/$1) at \`''${2:0:12}\`: $tests expected, 0 unexpected, 0 flaky, 0 skipped."
            }
            # views_block <base line> <row...>: `No failed attempts.` and the
            # Rendered views section, with its Base line unless empty.
            views_block() {
              local base=$1
              shift
              printf '%s\n' "No failed attempts." "" "#### Rendered views" ""
              [ -z "$base" ] || printf '%s\n' "Base: $base." ""
              printf '%s\n' "| View | Base | Head |" "|---|---|---|" "$@"
            }
            # view_row <view> <base cell>: the row of <view>, beside the
            # views report's image in ttl-30d.
            view_row() {
              local path=${headNetwork}
              [ "$1" != view-fleet.png ] || path=${headFleet}
              echo "| \`$1\` | $2 | ![head $1]($v_url$path) |"
            }
            # base_image <view>: the base-views report's image in ttl-90d.
            base_image() {
              echo "![base $1](${evidenceOrigin}/ttl-90d/v1/$bv_obs/${baseFleet})"
            }
            # expect_comment_lines <line...>: the row's comment.md holds
            # each line exactly.
            expect_comment_lines() {
              local line
              jq -j '.body' "$STUB_STATE/comments.jsonl" > "$TMPDIR/comment.md"
              for line in "$@"; do
                grep -qxF -- "$line" "$TMPDIR/comment.md" || fail "comment.md lacks the line $line"
              done
            }

            # views-base-main: main's onPush run publishes the base-views
            # report of publishedBaseRev to ttl-90d.
            jq -n '{items: [{number: 93, commit_sha: "${publishedBaseRev}", status: "succeeded"}], page: 1, has_next: false}' \
              > "$STUB_STATE/commits/${publishedBaseRev}.json"
            build 93 succeeded ${publishedBaseRev} "[$(report succeeded ${reports.base-views})]"
            run views-base-main main --rev ${publishedBaseRev} --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded ${evidenceOrigin}/ttl-90d/v1/$bv_obs/" \
              "PUBLISH-EVIDENCE: published (report $bv_obs, passed=true)"
            expect_api "$(api_commit ${publishedBaseRev})" "$(api_build 93)"
            expect_s3 "$(upload rw90 "$bv90" "''${base_views_bundle[@]}")"
            expect_bundle "$objects/$bv90" ${reports.base-views} "''${base_views_bundle[@]}"
            expect_no_comment

            # pr-views-unpublished-base: the merge base's report (the
            # recovered one) was never published from main, so both base
            # cells say so.
            jq -n '{merge_base_commit: {sha: "${unpublishedBaseRev}"}}' > "$STUB_STATE/compares/main...${viewsRev}.json"
            jq -n '{items: [{number: 91, commit_sha: "${unpublishedBaseRev}", status: "succeeded"}], page: 1, has_next: false}' \
              > "$STUB_STATE/commits/${unpublishedBaseRev}.json"
            build 91 succeeded ${unpublishedBaseRev} "[$(report succeeded ${reports.recovered})]"
            build 90 succeeded ${viewsRev} "[$(report succeeded ${reports.views})]"
            event 90 succeeded ${viewsRev} 16 "" main
            run pr-views-unpublished-base event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded $v_url" \
              "PUBLISH-EVIDENCE: published (report $v_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #16"
            expect_api "$(api_build 90)" "$(api_github "compare/main...${viewsRev}")" \
              "$(api_commit ${unpublishedBaseRev})" "$(api_build 91)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$v_obs/receipt.json")" \
              "$(upload rw30 "$v30" "''${views_bundle[@]}")" \
              "$(req GET 404 ro "$ttl90/v1/$r_obs/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 16)" application/json)"
            expect_bundle "$objects/$v30" ${reports.views} "''${views_bundle[@]}"
            expect_receipt "$objects/$v30/receipt.json" ${reports.views} true "$steady_counts" \
              "$(destination ttl-30d "$v_obs")" "''${views_bundle[@]}"
            expect_comments 1
            unpublished="unavailable: the base report is not published in the last 90 days"
            affected_comment passed "$(views_line 90 ${viewsRev})" "$v_url" \
              "$(views_block "\`${lib.substring 0 12 unpublishedBaseRev}\`, the merge base with \`main\`" \
                "$(view_row view-fleet.png "$unpublished")" "$(view_row view-network.png "$unpublished")")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_comment_lines "#### Rendered views" \
              "| \`view-fleet.png\` | $unpublished | ![head view-fleet.png](''${v_url}${headFleet}) |" \
              "| \`view-network.png\` | $unpublished | ![head view-network.png](''${v_url}${headNetwork}) |"
            expect_marker 16 current "$v_obs" 90 ${viewsRev}

            # pr-views-base: the merge base's report is main's base-views
            # report, which has view-fleet.png only.
            jq -n '{merge_base_commit: {sha: "${publishedBaseRev}"}}' > "$STUB_STATE/compares/main...${laterRev}.json"
            build 92 succeeded ${laterRev} "[$(report succeeded ${reports.views})]"
            event 92 succeeded ${laterRev} 17 "" main
            run pr-views-base event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $v_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #17"
            expect_api "$(api_build 92)" "$(api_github "compare/main...${laterRev}")" \
              "$(api_commit ${publishedBaseRev})" "$(api_build 93)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$v_obs/receipt.json")" \
              "$(req GET 200 rw30 "$v30/receipt.json")" \
              "$(req GET 200 ro "$bv90/receipt.json")" \
              "$(req GET 200 ro "$bv90/playwright-report/completion.json")" \
              "$(req PUT 200 rw30 "$(marker_key 17)" application/json)"
            expect_comments 1
            no_network='unavailable: the base report has no `view-network.png`'
            affected_comment passed "$(views_line 92 ${laterRev})" "$v_url" \
              "$(views_block "\`${lib.substring 0 12 publishedBaseRev}\`, the merge base with \`main\`" \
                "$(view_row view-fleet.png "$(base_image view-fleet.png)")" "$(view_row view-network.png "$no_network")")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_comment_lines "#### Rendered views" \
              "| \`view-fleet.png\` | ![base view-fleet.png](${evidenceOrigin}/ttl-90d/v1/$bv_obs/${baseFleet}) | ![head view-fleet.png](''${v_url}${headFleet}) |" \
              "| \`view-network.png\` | $no_network | ![head view-network.png](''${v_url}${headNetwork}) |"
            expect_marker 17 current "$v_obs" 92 ${laterRev}

            # pr-views-main-fallback: no merge base (the compare API knows
            # no such head), so main's newest commits are tried in order:
            # the first's report is unpublished, the second's is the base.
            jq -n '[{sha: "${unpublishedBaseRev}"}, {sha: "${publishedBaseRev}"}]' > "$STUB_STATE/branches/main.json"
            build 94 succeeded ${fallbackRev} "[$(report succeeded ${reports.views})]"
            event 94 succeeded ${fallbackRev} 18 "" main
            run pr-views-main-fallback event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $v_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #18"
            expect_api "$(api_build 94)" "$(api_github "compare/main...${fallbackRev}")" \
              "$(api_github "commits?sha=main&per_page=5")" \
              "$(api_commit ${unpublishedBaseRev})" "$(api_build 91)" \
              "$(api_commit ${publishedBaseRev})" "$(api_build 93)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$v_obs/receipt.json")" \
              "$(req GET 200 rw30 "$v30/receipt.json")" \
              "$(req GET 404 ro "$ttl90/v1/$r_obs/receipt.json")" \
              "$(req GET 200 ro "$bv90/receipt.json")" \
              "$(req GET 200 ro "$bv90/playwright-report/completion.json")" \
              "$(req PUT 200 rw30 "$(marker_key 18)" application/json)"
            expect_comments 1
            affected_comment passed "$(views_line 94 ${fallbackRev})" "$v_url" \
              "$(views_block "\`${
                lib.substring 0 12 publishedBaseRev
              }\`, the newest commit of \`main\` whose report is published" \
                "$(view_row view-fleet.png "$(base_image view-fleet.png)")" "$(view_row view-network.png "$no_network")")"
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_comment_lines \
              "Base: \`${
                lib.substring 0 12 publishedBaseRev
              }\`, the newest commit of \`main\` whose report is published."
            expect_marker 18 current "$v_obs" 94 ${fallbackRev}

            # pr-views-none: the steady report has no view, so its comment
            # has no section, and no base is looked up although its merge
            # base is known.
            jq -n '{merge_base_commit: {sha: "${publishedBaseRev}"}}' > "$STUB_STATE/compares/main...${affectedRev}.json"
            event 55 succeeded ${affectedRev} 19 "" main
            run pr-views-none event --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: unchanged (report $s_obs, passed=true)" \
              "PUBLISH-EVIDENCE: commented #19"
            expect_api "$(api_build 55)" "$api_comment"
            expect_s3 \
              "$(req HEAD 404 ro "$ttl90/v1/$s_obs/receipt.json")" \
              "$(req GET 200 rw30 "$s30/receipt.json")" \
              "$(req PUT 200 rw30 "$(marker_key 19)" application/json)"
            expect_comments 1
            steady_comment "[build 55](https://nixbot.example/builds/55) at \`${lib.substring 0 12 affectedRev}\`: $tests expected, 0 unexpected, 0 flaky, 0 skipped."
            expect_comment_body "$TMPDIR/expected-comment.md"
            expect_comment_lines "No failed attempts."
            if grep -qF "Rendered views" "$TMPDIR/comment.md"; then
              fail "comment.md has a Rendered views section"
            fi
            expect_marker 19 current "$s_obs" 55 ${affectedRev}
            NIXBOT_EVENT_KIND=build_finished

            rm -rf "$objects"
            mv "$TMPDIR/objects.v3" "$objects"

            # 8 pr-credential-confinement, the program's half, across every
            # pull request row: ttl-90d was only read (HEAD, or GET for a
            # base report's views) and only with the read-only credential,
            # and every other request used the ttl-30d read-write one. After
            # those rows ttl-90d still holds exactly main's objects.
            name=pr-credential-confinement
            jq -se --arg ttl90 "$ttl90/" --arg ttl30 "$ttl30/" '
              [.[] | select(.row | startswith("pr-"))]
              | length > 0 and all(.[];
                  if .key | startswith($ttl90)
                  then (.method == "HEAD" or .method == "GET") and .scope == "object-read-only" and .prefix == [$ttl90]
                  else .scope == "object-read-write" and .prefix == [$ttl30] end)' \
              "$TMPDIR/s3-rows.jsonl" > /dev/null \
              || fail "pull request S3 requests $(jq -sc '[.[] | select(.row | startswith("pr-"))]' "$TMPDIR/s3-rows.jsonl")"
            diff -r "$TMPDIR/objects.main/$ttl90" "$objects/$ttl90" || fail "a pull request row changed ttl-90d"

            # A failed PUT names its key, and no receipt follows it.
            s90=$ttl90/v1/$s_obs
            build 41 succeeded ${prRev} "[$(report succeeded ${reports.steady})]"
            event 41 succeeded ${prRev}
            echo "PUT $s90/run.json" > "$STUB_STATE/fail"
            run upload-500 event --upload
            rm "$STUB_STATE/fail"
            expect_status 1
            expect_lines
            expect_line "error: upload failed: PUT sciexp/$s90/run.json returned HTTP 500"
            expect_s3 \
              "$(req GET 404 rw90 "$s90/receipt.json")" \
              "$(req PUT 200 rw90 "$s90/playwright-report/completion.json" application/json)" \
              "$(req PUT 500 rw90 "$s90/run.json" application/json)"
            [ ! -e "$objects/$s90/receipt.json" ] || fail "a receipt exists after a failed upload"
            expect_no_comment

            # 9 non-pr-build-finished: a build without a pull request (another
            # build of the same report) completes the publication in ttl-90d
            # with no probe and no comment; with --out too, the local receipt
            # is the uploaded one.
            build 42 succeeded ${prRev} "[$(report succeeded ${reports.steady})]"
            event 42 succeeded ${prRev}
            run non-pr-build-finished event --out "$pub/non-pr" --upload
            expect_status 0
            expect_lines \
              "PUBLISH-EVIDENCE: uploaded ${evidenceOrigin}/ttl-90d/v1/$s_obs/" \
              "PUBLISH-EVIDENCE: published (report $s_obs, passed=true)"
            expect_api "$(api_build 42)"
            expect_s3 "$(upload rw90 "$s90" "''${steady_bundle[@]}")"
            expect_bundle "$objects/$s90" ${reports.steady} "''${steady_bundle[@]}"
            expect_bundle "$pub/non-pr" ${reports.steady} "''${steady_bundle[@]}"
            expect_receipt "$objects/$s90/receipt.json" ${reports.steady} true "$steady_counts" \
              "$(destination ttl-90d "$s_obs")" "''${steady_bundle[@]}"
            cmp "$objects/$s90/receipt.json" "$pub/non-pr/receipt.json" || fail "the local receipt differs"
            expect_no_comment
            [ -z "$(find "$objects/$ttl30/v1/$s_obs" -type f -print -quit 2> /dev/null)" ] || fail "a non-PR build wrote under ttl-30d"

            # Missing upload credentials stop the run before any request.
            event 50 succeeded ${prRev} 7
            unset R2_EVIDENCE_SECRET_ACCESS_KEY
            run missing-r2-env event --upload
            export R2_EVIDENCE_SECRET_ACCESS_KEY=${parentSecret}
            expect_status 1
            expect_line "error: R2_EVIDENCE_SECRET_ACCESS_KEY is not set (required by --upload)"
            expect_build_requests none
            expect_no_comment

            # Over every row without a pull request: one ttl-90d read-write
            # credential, never a probe or the read-only credential.
            name=non-pr-rows
            jq -se --arg ttl90 "$ttl90/" '
              [.[] | select(.row | startswith("pr-") | not)]
              | length > 0 and all(.[];
                  .method != "HEAD" and .scope == "object-read-write" and .prefix == [$ttl90])' \
              "$TMPDIR/s3-rows.jsonl" > /dev/null \
              || fail "S3 requests $(jq -sc '[.[] | select(.row | startswith("pr-") | not)]' "$TMPDIR/s3-rows.jsonl")"

            # 10: over every row, requests carried the parent's access key
            # id, never the parent secret.
            grep -aqF "Credential=${accessKeyId}/" "$STUB_STATE/raw.log" \
              || { echo "no request carried the parent access key id" >&2; exit 1; }
            if grep -aqF ${parentSecret} "$STUB_STATE/raw.log"; then
              echo "a request carried the parent secret" >&2
              exit 1
            fi

            [ -z "$(find "$pub" -maxdepth 1 -name '.publish-evidence.*' -print -quit)" ] \
              || { echo "a staging directory outlived its run" >&2; exit 1; }

            touch $out
          '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        publish-evidence-rehearsal.class = "medium";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        inherit publish-evidence-rehearsal;
      };
    };
}
