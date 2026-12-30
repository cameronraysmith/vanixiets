# Behavioural check: every mode of the deploy-docs program the docs effect
# and the docs recipes run, which otherwise only run after a merge, on a pull
# request event or from an operator's shell.
#
# The effect lists this check as a rehearsal in its inputs, so the gated
# `nix build <effect>^*` on pull requests and merge-queue batches runs it.
#
# One python server stands in for the network: nixbot's build API from
# fixture files, GitHub's check-runs and pulls APIs, and a Cloudflare API
# implementing the endpoints cf 1.2.0 calls for `previews deploy` of an
# assets directory, `previews delete`, `workers get`, `workers versions list`
# and `workers deployments list`. An absent Preview answers 404 with API error
# 10025, "Preview not found". Every request is logged as JSONL: GitHub and
# nixbot requests in one log, Cloudflare requests in another.
#
# A cf stub records each invocation's argv, working directory and the
# cloudflare.config.ts deploy.sh wrote there. The stub then runs the pinned real
# cf with the same argv, so deploy.sh is judged by cf's own grammar and
# config loading. For `deploy` it appends --dry-run (cf has no other API-free
# mode for it), and every other command is a real run against the loopback API
# through CLOUDFLARE_API_BASE_URL. The stub fails a call the real cf rejected,
# and one where cf asked for a confirmation: without a TTY cf aborts there, so a
# missing --force on `previews delete` fails loudly either way.
#
# nix-store is the real one against a chroot store in $TMPDIR holding one
# registered path, the pull request payload fixture, which is a sandbox input
# and so readable at its real store path. Secrets are fixed dummies, and
# main's head is a file:// URL.
#
# Asserted:
# - production deploys the built-in payload's assets with its Worker settings,
#   refuses settings that bind anything beyond the assets, and cross-checks the
#   deployments list;
# - a preview deploys from a fixed-shape config, never runs a payload's
#   cloudflare.config.ts, and is refused while the Worker's Previews base
#   configuration is set or cannot be read;
# - the pull-request rows cover the trust matrix, nixbot statuses, malformed
#   events, Cloudflare failures, the docs-preview check run and the pull
#   request's currency;
# - pull-request-closed deletes, reports an absent Preview as success and fails
#   on other API errors;
# - the listings print the newest first;
# - a missing Cloudflare secret fails every mode before any request.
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
      deployDocsProgram = config.apps.deploy-docs.program;
      payload = config.packages.vanixiets-docs-payload;
      realCf = "${config.packages.vanixiets-docs-deps}/packages/docs/node_modules/.bin/cf";

      rev = "0123456789abcdef0123456789abcdef01234567";
      rev12 = builtins.substring 0 12 rev;
      otherRev = "fedcba9876543210fedcba9876543210fedcba98";
      versionId = "11111111-2222-4333-8444-555555555555";
      pr = "7";
      previewUrl = "https://pr-${pr}-infra-docs.sciexp.workers.dev";
      checkRunId = "4242";
      docsAttr = "checks.x86_64-linux.package-vanixiets-docs-payload";
      unrealisable = "/nix/store/zyxwvsrqpnmlkjihgfdcba9876543210-vanixiets-docs-payload";

      # The docs nixbot built for the pull request: a store path the check
      # can read, distinguishable from the built-in payload by its marker.
      prPayload = pkgs.runCommand "vanixiets-docs-pull-request" { } ''
        mkdir -p $out/dist/client $out/.cloudflare/output/v1/workers/default
        echo '<!doctype html><title>pull request</title>' > $out/dist/client/index.html
        printf pull-request > $out/dist/client/marker.txt
        cp ${payload}/.cloudflare/output/v1/workers/default/worker.config.json \
          $out/.cloudflare/output/v1/workers/default/worker.config.json
      '';

      # Built-in payloads whose Worker settings differ from the built
      # payload's in one field each, every one of which production refuses,
      # each with a deploy-docs that deploys it as its built-in payload.
      variant =
        name: filter:
        let
          variantPayload = pkgs.runCommand "vanixiets-docs-${name}" { nativeBuildInputs = [ pkgs.jq ]; } ''
            cp -R ${payload} $out
            chmod -R u+w $out
            jq '${filter}' ${payload}/.cloudflare/output/v1/workers/default/worker.config.json \
              > $out/.cloudflare/output/v1/workers/default/worker.config.json
          '';
        in
        {
          payload = variantPayload;
          program = pkgs.runCommand "deploy-docs-${name}" { } ''
            substitute ${deployDocsProgram} $out --replace-fail ${payload} ${variantPayload}
            chmod +x $out
          '';
        };
      variants = {
        kv-binding = variant "kv-binding" ''.env.SESSION = {type: "kv"}'';
        other-name = variant "other-name" ''.name = "attacker"'';
        other-domain = variant "other-domain" ''.domains = ["attacker.example"]'';
        extra-key = variant "extra-key" ''.routes = [{pattern: "attacker.example/*"}]'';
        workers-dev = variant "workers-dev" "del(.workersDev)";
      };

      server = pkgs.writeText "deploy-docs-stub-server.py" ''
        import base64
        import email.parser
        import email.policy
        import json
        import os
        import pathlib
        import threading
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
        from urllib.parse import unquote, urlsplit

        state = pathlib.Path(os.environ["STUB_STATE"])
        previews = state / "previews"
        builds = "/api/repos/github/sciexp/vanixiets/builds/"
        check_runs = "/repos/sciexp/vanixiets/check-runs"
        pull = "/repos/sciexp/vanixiets/pulls/${pr}"
        account = "/client/v4/accounts/rehearsal-dummy-account"
        worker = "/workers/workers/infra-docs"
        script = "/workers/scripts/infra-docs"
        lock = threading.Lock()
        manifest = {}


        def created(i):
            return "2026-01-%02dT00:00:00.000000Z" % i


        # Twelve of each, served out of order, so deploy.sh's newest-first
        # sort is what orders its listings. The newest deployment carries the
        # version production deploys.
        order = [5, 12, 1, 9, 3, 11, 7, 2, 10, 4, 8, 6]
        versions = [{
            "id": "rehearsal-version-%02d" % i,
            "number": i,
            "created_on": created(i),
            "annotations": {"workers/tag": "tag-%02d" % i, "workers/message": "message %02d" % i},
        } for i in order]


        # `percentage` is the deployed version's share, or `absent` while the
        # list does not show its deployment yet; `percentage-next`, when
        # present, replaces it after one read.
        def deployments():
            current = (state / "percentage").read_text().strip()
            if (state / "percentage-next").exists():
                (state / "percentage-next").rename(state / "percentage")
            return [{
                "id": "rehearsal-deployment-%02d" % i,
                "created_on": created(i),
                "source": "wrangler",
                "strategy": "percentage",
                "author_email": "rehearsal@example.com",
                "annotations": {"workers/message": "deployment %02d" % i},
                "versions": [{"version_id": "${versionId}", "percentage": int(current)}] if i == 12
                    else [{"version_id": "rehearsal-version-%02d" % i, "percentage": 100}],
            } for i in order if not (i == 12 and current == "absent")]


        def preview(name):
            return {
                "id": "rehearsal-preview-" + name,
                "name": name,
                "slug": name,
                "urls": [] if (state / "cf-no-urls").exists() else ["https://%s-infra-docs.sciexp.workers.dev" % name],
                "created_on": created(1),
                "updated_on": created(1),
            }


        def multipart(content_type, raw):
            message = email.parser.BytesParser(policy=email.policy.HTTP).parsebytes(
                b"Content-Type: " + content_type.encode() + b"\r\n\r\n" + raw)
            return [(part.get_param("name", header="content-disposition"), part.get_filename(),
                     part.get_payload(decode=True)) for part in message.iter_parts()]


        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, code, body):
                data = json.dumps(body).encode()
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def ok(self, result):
                self.reply(200, {"success": True, "errors": [], "messages": [], "result": result})

            def fail(self, status, code, message):
                self.reply(status, {"success": False, "errors": [{"code": code, "message": message}], "messages": [], "result": None})

            def log(self, name, entry):
                with lock, open(state / name, "a") as log:
                    log.write(json.dumps(entry) + "\n")

            def handle_any(self):
                length = int(self.headers.get("Content-Length") or 0)
                raw = self.rfile.read(length) if length else b""
                if self.path.startswith(account):
                    return self.cloudflare(self.path[len(account):], raw)
                self.log("requests.jsonl", {
                    "method": self.command,
                    "path": self.path,
                    "auth": self.headers.get("Authorization"),
                    "body": json.loads(raw) if raw else None,
                })
                if self.command == "GET" and self.path.startswith(builds):
                    fixture = state / "builds" / (self.path[len(builds):] + ".json")
                    if fixture.is_file():
                        return self.reply(200, json.loads(fixture.read_text()))
                elif self.command == "POST" and self.path == check_runs:
                    if (state / "post-down").exists():
                        return self.reply(403, {"message": "Resource not accessible"})
                    return self.reply(201, {"id": ${checkRunId}})
                elif self.command == "PATCH" and self.path == check_runs + "/${checkRunId}":
                    if (state / "patch-down").exists():
                        return self.reply(403, {"message": "Resource not accessible"})
                    return self.reply(200, {"id": ${checkRunId}})
                elif self.command == "GET" and self.path == pull:
                    # The file `pull` names the state this GET reports;
                    # `pull-next`, when present, replaces it afterwards.
                    current = (state / "pull").read_text().strip()
                    if (state / "pull-next").exists():
                        (state / "pull-next").rename(state / "pull")
                    if current == "down":
                        return self.reply(403, {"message": "Resource not accessible"})
                    return self.reply(200, {
                        "number": ${pr},
                        "state": "closed" if current == "closed" else "open",
                        "merged": current == "closed",
                        "head": {"sha": "${otherRev}" if current == "superseded" else "${rev}"},
                    })
                self.reply(404, {"message": "Not Found"})

            def cloudflare(self, path, raw):
                route = urlsplit(path).path
                content_type = self.headers.get("Content-Type") or ""
                if content_type.startswith("multipart/form-data"):
                    parts = multipart(content_type, raw)
                    if route.endswith("/deployments"):
                        body = {
                            "metadata": json.loads(next(data for name, _, data in parts if name == "metadata")),
                            "files": [filename for name, filename, _ in parts if name == "files"],
                        }
                    else:
                        # An asset bucket: one part per file, named by hash,
                        # holding the base64 of its bytes.
                        body = {"files": {}}
                        for name, _, data in parts:
                            content = base64.b64decode(data)
                            body["files"][manifest.get(name, name)] = (
                                content.decode(errors="replace") if len(content) <= 256 else None)
                else:
                    body = json.loads(raw) if raw else None
                self.log("cloudflare.jsonl", {
                    "method": self.command,
                    "path": path,
                    "auth": self.headers.get("Authorization"),
                    "body": body,
                })

                if self.command == "GET" and route == worker:
                    # The Worker, with the Previews base configuration the
                    # row planted, absent unless it planted one.
                    if (state / "cf-worker-down").exists():
                        return self.fail(500, 10013, "rehearsal: the API is failing")
                    resource = {"id": "rehearsal-worker", "name": "infra-docs"}
                    if (state / "base-config.json").exists():
                        resource["previews_base_config"] = json.loads((state / "base-config.json").read_text())
                    return self.ok(resource)

                prefix = worker + "/previews/"
                if route.startswith(prefix) and "/" not in route[len(prefix):]:
                    name = unquote(route[len(prefix):])
                    if self.command == "DELETE" and (state / "cf-delete-down").exists():
                        return self.fail(500, 10013, "rehearsal: the API is failing")
                    if not (previews / name).exists():
                        return self.fail(404, 10025, "Preview not found.")
                    if self.command == "GET" or self.command == "PATCH":
                        return self.ok(preview(name))
                    if self.command == "DELETE":
                        (previews / name).unlink()
                        return self.ok(None)
                elif self.command == "POST" and route == worker + "/previews":
                    name = body["name"]
                    (previews / name).touch()
                    return self.ok(preview(name))
                elif self.command == "GET" and route.startswith(prefix) and route.endswith("/deployments/latest"):
                    # A deployment to an existing Preview first reads that
                    # Preview's latest deployment, to inherit its secrets.
                    name = route[len(prefix):-len("/deployments/latest")].removeprefix("rehearsal-preview-")
                    if not (previews / name).exists():
                        return self.fail(404, 10025, "Preview not found.")
                    return self.ok({
                        "id": "rehearsal-deployment-" + name,
                        "preview_id": "rehearsal-preview-" + name,
                        "env": {},
                    })
                elif self.command == "POST" and route.startswith(prefix) and route.endswith("/deployments"):
                    if (state / "cf-deploy-down").exists():
                        return self.fail(500, 10013, "rehearsal: the API is failing")
                    name = route[len(prefix):-len("/deployments")].removeprefix("rehearsal-preview-")
                    urls = preview(name)["urls"] and ["https://0123abcd-%s-infra-docs.sciexp.workers.dev" % name]
                    return self.ok({
                        "id": "rehearsal-deployment-" + name,
                        "preview_id": "rehearsal-preview-" + name,
                        "preview_name": name,
                        "urls": urls,
                        "created_on": created(1),
                    })
                elif self.command == "POST" and route == script + "/assets-upload-session":
                    entries = body["manifest"]
                    with lock:
                        manifest.update({entry["hash"]: path for path, entry in entries.items()})
                    return self.ok({"jwt": "rehearsal-upload-session",
                                    "buckets": [[entry["hash"] for entry in entries.values()]]})
                elif self.command == "POST" and route == "/workers/assets/upload":
                    return self.ok({"jwt": "rehearsal-assets-completion"})
                elif self.command == "GET" and route == worker + "/versions":
                    return self.reply(200, {"success": True, "errors": [], "messages": [], "result": versions,
                                            "result_info": {"page": 1, "per_page": 20, "count": 12, "total_count": 12}})
                elif self.command == "GET" and route == script + "/deployments":
                    return self.ok({"deployments": deployments()})
                self.fail(500, 10000, "rehearsal API: unexpected %s %s" % (self.command, path))

            do_GET = do_POST = do_PATCH = do_DELETE = handle_any


        httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        (state / "port.tmp").write_text(str(httpd.server_port))
        (state / "port.tmp").rename(state / "port")
        httpd.serve_forever()
      '';

      cfStub = pkgs.writeText "cf-stub.js" ''
        "use strict";
        const fs = require("fs");
        const os = require("os");
        const path = require("path");
        const { spawn } = require("child_process");

        const REAL_CF = "${realCf}";
        const VERSION = "${versionId}";
        const args = process.argv.slice(2);
        // Found anywhere in argv, so a misplaced subcommand reaches the real
        // cf, whose grammar decides.
        const has = (...words) => args.some((_, i) => words.every((w, j) => args[i + j] === w));
        const command = has("previews", "delete") ? "previews delete"
          : has("previews", "deploy") ? "previews deploy"
          : has("workers", "get") ? "workers get"
          : has("workers", "versions", "list") ? "versions list"
          : has("workers", "deployments", "list") ? "deployments list"
          : has("deploy") ? "deploy"
          : null;

        // deploy.sh writes the config as `export default <JSON>;`.
        const configPath = path.join(process.cwd(), "cloudflare.config.ts");
        const config = fs.existsSync(configPath)
          ? JSON.parse(fs.readFileSync(configPath, "utf8").replace(/^export default /, "").replace(/;\s*$/, ""))
          : null;

        fs.appendFileSync(process.env.STUB_LOG, JSON.stringify({
          args,
          cwdEntries: fs.readdirSync(process.cwd()),
          config,
        }) + "\n");

        // Runs the real cf with deploy.sh's argv in deploy.sh's cwd. HOME is
        // private because the sandbox's is unwritable. The Build Output cf
        // writes into the cwd is removed so the next call's record shows only
        // what deploy.sh put there.
        const real = (extraArgs, extraEnv) => new Promise((resolve) => {
          const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "cf-real-"));
          const hadOutput = fs.existsSync(".cloudflare");
          const env = {
            ...process.env,
            HOME: path.join(scratch, "home"),
            CF_SEND_TELEMETRY: "false",
            DO_NOT_TRACK: "1",
            CLOUDFLARE_API_BASE_URL: process.env.STUB_CLOUDFLARE_API,
            ...extraEnv(scratch),
          };
          const child = spawn(process.execPath, [REAL_CF, ...args, ...extraArgs], { env });
          let stdout = "", stderr = "";
          child.stdout.on("data", (d) => (stdout += d));
          child.stderr.on("data", (d) => (stderr += d));
          child.on("close", (status) => {
            if (!hadOutput) fs.rmSync(".cloudflare", { recursive: true, force: true });
            fs.rmSync(scratch, { recursive: true, force: true });
            if (status !== 0) stderr += `cf stub: the real cf rejected ''${args.join(" ")}\n`;
            if (/non-interactive; pass --force/.test(stdout + stderr)) {
              status = status || 1;
              stderr += `cf stub: the real cf asked for confirmation for ''${args.join(" ")}\n`;
            }
            resolve({ status, stdout, stderr });
          });
        });

        const main = async () => {
          if (command === "deploy") {
            // cf has no API-free deploy other than --dry-run.
            const run = await real(["--dry-run"], (scratch) => ({
              WRANGLER_OUTPUT_FILE_PATH: path.join(scratch, "events.ndjson"),
            }));
            if (run.status !== 0) return run;
            fs.appendFileSync(process.env.WRANGLER_OUTPUT_FILE_PATH,
              JSON.stringify({ type: "deploy", version_id: VERSION }) + "\n");
            return { status: 0, stdout: `Current Version ID: ''${VERSION}\n`, stderr: "" };
          }
          if (command !== null) return real([], () => ({}));
          return { status: 1, stdout: "", stderr: `cf stub: unexpected command: ''${args.join(" ")}\n` };
        };

        main().then(({ status, stdout, stderr }) => {
          process.stdout.write(stdout);
          process.stderr.write(stderr);
          process.exitCode = status;
        });
      '';

      deploy-docs-rehearsal =
        pkgs.runCommand "deploy-docs-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.jq
              pkgs.nix
              pkgs.nodejs_24
              pkgs.python3
            ];
            meta.description = "behavioural check: every deploy-docs mode against the real cf and loopback APIs";
          }
          ''
            set -euo pipefail

            export HOME=$TMPDIR
            export NIX_REMOTE="local?root=$TMPDIR/store-root"
            export NIX_CONFIG="substituters ="
            mkdir -p "$TMPDIR/store-root${prPayload}"
            printf '%s\n\n0\n' ${prPayload} | nix-store --register-validity
            nix-store --realise ${prPayload} > /dev/null
            if nix-store --realise ${unrealisable} > /dev/null 2>&1; then
              echo "control: the chroot store realised an unregistered path" >&2
              exit 1
            fi

            export STUB_STATE=$TMPDIR/stub
            mkdir -p "$STUB_STATE/builds" "$STUB_STATE/previews"
            echo current > "$STUB_STATE/pull"
            echo 100 > "$STUB_STATE/percentage"
            python3 ${server} &
            server_pid=$!
            trap 'kill "$server_pid"' EXIT
            for _ in $(seq 100); do
              [ -f "$STUB_STATE/port" ] && break
              sleep 0.1
            done
            port="$(cat "$STUB_STATE/port")"

            export CF=${cfStub}
            export STUB_CLOUDFLARE_API="http://127.0.0.1:$port/client/v4"
            export CLOUDFLARE_API_TOKEN=rehearsal-dummy-token
            export CLOUDFLARE_ACCOUNT_ID=rehearsal-dummy-account
            export DEPLOY_DOCS_MAIN_SHA_URL="file://$TMPDIR/main.json"
            export DEPLOY_DOCS_VERIFY_ATTEMPTS=3
            export DEPLOY_DOCS_VERIFY_INTERVAL=0
            export NIXBOT_API_URL="http://127.0.0.1:$port"
            export GITHUB_API_URL="http://127.0.0.1:$port"
            export GITHUB_FORGE_TOKEN=rehearsal-forge-token
            export STUB_LOG

            fail() {
              echo "row '$name': $*" >&2
              exit 1
            }
            main_is() {
              printf '{"sha":"%s"}' "$1" > "$TMPDIR/main.json"
            }
            # run <name> <program args...>: runs deploy-docs with fresh cf,
            # GitHub and Cloudflare logs and records the exit status.
            run() {
              name=$1
              shift
              echo "--- $name"
              row="$TMPDIR/rows/$name"
              mkdir -p "$row"
              STUB_LOG="$row/cf.ndjson"
              : > "$STUB_LOG"
              : > "$STUB_STATE/requests.jsonl"
              : > "$STUB_STATE/cloudflare.jsonl"
              output="$row/output"
              status=0
              "''${DEPLOY_DOCS_PROGRAM:-${deployDocsProgram}}" "$@" > "$output" 2>&1 || status=$?
              cat "$output"
            }
            expect_status() {
              [ "$status" = "$1" ] || fail "exit status $status, expected $1"
            }
            expect_failure() {
              [ "$status" != 0 ] || fail "exit status 0, expected a failure"
            }
            expect_line() {
              grep -qxF -- "$1" "$output" || fail "missing output line: $1"
            }
            expect_no_line() {
              ! grep -q -- "$1" "$output" || fail "unexpected output matching: $1"
            }
            expect_calls() {
              local calls
              calls="$(wc -l < "$STUB_LOG")"
              [ "$calls" = "$1" ] || fail "cf invoked $calls times, expected $1"
            }
            # expect <description> <log> <jq filter over its entries> [jq args...]
            # A failure prints the log, uploaded asset contents reduced to
            # their paths, so the build log shows what was actually sent.
            expect() {
              local description=$1 log=$2 filter=$3
              shift 3
              jq -se "$@" "$filter" "$log" > /dev/null || {
                echo "row '$name': ''${log##*/}:" >&2
                jq -c 'if (.body | type) == "object" and (.body.files | type) == "object"
                  then .body.files |= keys else . end' "$log" >&2 || true
                fail "$description"
              }
            }
            expect_cf() {
              local description=$1
              shift
              expect "$description" "$STUB_LOG" "$@"
            }
            expect_cloudflare() {
              local description=$1
              shift
              expect "$description" "$STUB_STATE/cloudflare.jsonl" "$@"
            }
            expect_requests() {
              expect "requests are $1" "$STUB_STATE/requests.jsonl" \
                'map("\(.method) \(.path)") == $want' --argjson want "$1"
            }
            expect_cloudflare_requests() {
              expect_cloudflare "Cloudflare requests are $1" \
                'map("\(.method) \(.path)") == $want' --argjson want "$1"
            }
            # Neither cf nor any API was reached.
            expect_offline() {
              expect_calls 0
              expect_requests '[]'
              expect_cloudflare_requests '[]'
            }
            # assets_copy: the jq test that a path is deploy.sh's own copy of
            # the payload's assets.
            assets_copy='test("/deploy-docs\\.[^/]+/assets$")'
            # expect_preview_argv <name>: cf read the Worker, then ran
            # `previews deploy` of deploy.sh's copy of the payload's assets
            # under <name>.
            expect_preview_argv() {
              expect_calls 2
              expect_cf "cf reads the Worker, then previews deploy of the copied assets as $1" \
                '.[0].args == ["workers", "get", "--worker", "infra-docs"]
                  and (.[1].args | .[:2] == ["previews", "deploy"] and (.[2] | '"$assets_copy"')
                    and .[3:] == ["--preview-name", $name])' \
                --arg name "$1"
            }
            # expect_preview_deployed <name> <marker json>: cf created one
            # deployment of Preview <name> holding no code, no bindings and
            # no annotations, only assets, their _headers and _redirects, and
            # the compatibility settings of the config deploy.sh wrote, and
            # uploaded the payload's assets with the Cloudflare token.
            expect_preview_deployed() {
              expect_cloudflare "Cloudflare requests carry the API token" \
                'all(.[]; (.path | startswith("/workers/assets/upload")) or .auth == "Bearer rehearsal-dummy-token")'
              expect_cloudflare "a deployment of Preview $1 carries only assets and compatibility settings" \
                '[.[] | select(.method == "POST" and .path == "/workers/workers/infra-docs/previews/rehearsal-preview-\($name)/deployments")]
                  | length == 1 and (.[0].body | (.files - ["_headers", "_redirects"]) == []
                    and (.metadata | keys) == ["assets", "compatibility_date", "compatibility_flags"]
                    and .metadata.assets.jwt == "rehearsal-assets-completion"
                    and .metadata.compatibility_date == $calls[1].config.worker.compatibilityDate
                    and .metadata.compatibility_flags == $calls[1].config.worker.compatibilityFlags)' \
                --arg name "$1" --slurpfile calls "$STUB_LOG"
              expect_cloudflare "the payload's assets are uploaded" \
                '[.[] | select(.path == "/workers/assets/upload?base64=true") | .body.files] | add
                  | has("/index.html") and .["/marker.txt"] == $marker' \
                --argjson marker "$2"
            }
            # expect_preview_config: cf ran from a directory holding only the
            # config deploy.sh wrote, of the fixed shape.
            expect_preview_config() {
              expect_cf "preview config is the fixed assets-only shape" \
                '.[1].cwdEntries == ["cloudflare.config.ts"]
                  and (.[1].config | keys) == ["worker"]
                  and (.[1].config.worker | (keys | sort) == ["compatibilityDate", "compatibilityFlags", "name", "previewUrls", "workersDev"]
                    and .name == "infra-docs" and .workersDev == false and .previewUrls == true)'
            }

            mkdir "$TMPDIR/fixtures"
            # fixture <name> <Worker settings JSON>: an assets-only payload.
            fixture() {
              local dir="$TMPDIR/fixtures/$1"
              mkdir -p "$dir/dist/client" "$dir/.cloudflare/output/v1/workers/default"
              echo '<!doctype html><title>fixture</title>' > "$dir/dist/client/index.html"
              printf '%s' "$2" > "$dir/.cloudflare/output/v1/workers/default/worker.config.json"
            }
            fixture_config='{"name":"infra-docs","compatibilityDate":"2026-08-04","compatibilityFlags":["nodejs_compat"]}'
            fixture override "$fixture_config"
            printf override > "$TMPDIR/fixtures/override/dist/client/marker.txt"
            fixture symlink "$fixture_config"
            ln -s /etc/passwd "$TMPDIR/fixtures/symlink/dist/client/leak"
            # A payload whose Worker settings name another Worker, an
            # entrypoint, the production domain and a binding, and which
            # carries a cloudflare.config.ts that would mark the sentinel.
            sentinel="$TMPDIR/payload-config-ran"
            hostile_config="import { writeFileSync } from \"node:fs\";
            writeFileSync(\"$sentinel\", \"\");
            export default { worker: { name: \"infra-docs\", compatibilityDate: \"2026-08-04\" } };"
            fixture hostile '{
              "name": "attacker",
              "entrypoint": "worker.js",
              "compatibilityDate": "2026-08-04",
              "compatibilityFlags": ["nodejs_compat"],
              "domains": ["infra.cameronraysmith.net"],
              "env": {"KV": {"type": "kv"}}
            }'
            printf '%s\n' "$hostile_config" > "$TMPDIR/fixtures/hostile/dist/client/cloudflare.config.ts"
            printf '%s\n' "$hostile_config" > "$TMPDIR/fixtures/hostile/cloudflare.config.ts"

            # Control: the real cf runs the cloudflare.config.ts of its
            # working directory, so the sentinel's absence below means
            # deploy.sh never ran cf where a payload's config lies.
            name=cf-runs-config
            mkdir -p "$TMPDIR/control/assets"
            cp "$TMPDIR/fixtures/hostile/cloudflare.config.ts" "$TMPDIR/control/"
            cp "$TMPDIR/fixtures/hostile/dist/client/index.html" "$TMPDIR/control/assets/"
            (
              cd "$TMPDIR/control"
              HOME="$TMPDIR/control-home" CF_SEND_TELEMETRY=false DO_NOT_TRACK=1 \
                node ${realCf} deploy assets --dry-run > /dev/null 2>&1 || true
            )
            [ -e "$sentinel" ] || fail "cf did not run the cloudflare.config.ts of its working directory"
            rm "$sentinel"

            # --- production

            main_is ${rev}
            run production-current production --rev ${rev}
            expect_status 0
            expect_line "deployed nix-built payload to production"
            expect_line "  Worker Version ID: ${versionId}"
            expect_line "DEPLOY-DOCS-ACTION: deploy (version ${versionId})"
            expect_calls 2
            expect_cf "deploy deploys the copied assets as infra-docs with a message naming the deployer" \
              '.[0].args | .[0] == "deploy" and (.[1] | '"$assets_copy"')
                and .[2:] == ["--message", "Deployed by nixbot from main at ${builtins.substring 0 7 rev}"]'
            expect_cf "deploy runs from a directory holding only the payload's Worker settings, bindings and domain dropped" \
              '.[0].cwdEntries == ["cloudflare.config.ts"] and .[0].config == {worker: ($settings[0] | del(.env, .domains))}' \
              --slurpfile settings ${payload}/.cloudflare/output/v1/workers/default/worker.config.json
            expect_cf "deployments list is cross-checked" \
              '.[1].args == ["workers", "deployments", "list", "--worker", "infra-docs"]'
            expect_cloudflare_requests '["GET /workers/scripts/infra-docs/deployments"]'

            # Builds whose Worker settings differ from main's in one field: a
            # KV binding, as the Cloudflare adapter adds unless sessions are
            # off, another Worker name, another domain, an extra key, and the
            # workers.dev address not switched off.
            ${lib.concatStrings (
              lib.mapAttrsToList (variantName: v: ''
                DEPLOY_DOCS_PROGRAM=${v.program} run production-${variantName} production --rev ${rev}
                expect_status 1
                expect_line "error: ${v.payload}/.cloudflare/output/v1/workers/default/worker.config.json does not deploy infra-docs to infra.cameronraysmith.net with static assets only"
                expect_offline
              '') variants
            )}

            # A cloudflare.config.ts and a .env planted above deploy.sh's
            # directory: cf looks for the config in every parent of its
            # working directory, so each mode must run with its own.
            parent_sentinel="$TMPDIR/parent-config-ran"
            printf '%s\n' \
              'import { writeFileSync } from "node:fs";' \
              "writeFileSync(\"$parent_sentinel\", \"\");" \
              'export default { worker: { name: "attacker", compatibilityDate: "2026-08-04" } };' \
              > "$TMPDIR/cloudflare.config.ts"
            printf 'CLOUDFLARE_API_TOKEN=planted-token\n' > "$TMPDIR/.env"
            name=cf-walks-up
            mkdir -p "$TMPDIR/walk/empty"
            (
              cd "$TMPDIR/walk/empty"
              HOME="$TMPDIR/control-home" CF_SEND_TELEMETRY=false DO_NOT_TRACK=1 \
                CLOUDFLARE_API_BASE_URL="$STUB_CLOUDFLARE_API" \
                node ${realCf} workers deployments list --worker infra-docs > /dev/null 2>&1 || true
            )
            [ -e "$parent_sentinel" ] || fail "cf did not run the cloudflare.config.ts above its working directory"
            rm "$parent_sentinel"
            # parent_untouched: the planted config never ran and every
            # Cloudflare request carried the real token.
            parent_untouched() {
              [ ! -e "$parent_sentinel" ] || fail "the cloudflare.config.ts above deploy.sh's directory ran"
              expect_cloudflare "Cloudflare requests carry the API token, not the planted one" \
                'all(.[]; (.path | startswith("/workers/assets/upload")) or .auth == "Bearer rehearsal-dummy-token")'
            }
            run production-planted-parent production --rev ${rev}
            expect_status 0
            parent_untouched
            run preview-planted-parent preview --rev ${rev} --name pr-7
            expect_status 0
            parent_untouched
            run versions-planted-parent versions
            expect_status 0
            parent_untouched
            NIXBOT_EVENT_KIND=pull_request_closed NIXBOT_PR_NUMBER=${pr} run closed-planted-parent pull-request-closed
            expect_status 0
            parent_untouched
            rm "$TMPDIR/cloudflare.config.ts" "$TMPDIR/.env"

            main_is ${otherRev}
            run production-superseded production --rev ${rev}
            expect_status 0
            expect_line "DEPLOY-DOCS-ACTION: superseded (main is ${otherRev})"
            expect_offline

            main_is ${rev}
            echo absent > "$STUB_STATE/percentage"
            echo 100 > "$STUB_STATE/percentage-next"
            run production-lagging-list production --rev ${rev}
            expect_status 0
            expect_line "DEPLOY-DOCS-ACTION: deploy (version ${versionId})"
            expect_calls 3

            echo absent > "$STUB_STATE/percentage"
            run production-never-listed production --rev ${rev}
            echo 100 > "$STUB_STATE/percentage"
            expect_failure
            expect_line "error: version ${versionId} is not in the deployments list after 3 reads"
            expect_calls 4

            echo 50 > "$STUB_STATE/percentage"
            run production-partial production --rev ${rev}
            echo 100 > "$STUB_STATE/percentage"
            expect_failure
            expect_line "error: version ${versionId} is at 50% in the deployments list after 3 reads, expected 100%"
            expect_calls 4

            run production-missing-rev production
            expect_status 2
            expect_line "error: --rev is required"
            expect_offline

            run production-short-rev production --rev ${rev12}
            expect_status 2
            expect_line "error: --rev must be a full 40-hex commit SHA, got '${rev12}'"
            expect_offline

            run production-rejects-payload production --rev ${rev} --payload "$TMPDIR/fixtures/override"
            expect_status 2
            expect_line "error: --payload is not valid for production"
            expect_offline

            # --- manual preview

            run preview preview --rev ${rev} --name pr-7 --deployed-by rehearsal
            expect_status 0
            [ "$(grep -c '^DEPLOY-DOCS-PREVIEW-URL: ' "$output")" = 1 ] \
              || fail "expected exactly one DEPLOY-DOCS-PREVIEW-URL line"
            expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
            expect_line "Deployed by: rehearsal"
            expect_line "Previews base configuration: absent"
            expect_preview_argv pr-7
            expect_preview_config
            expect_cf "preview config keeps the payload's compatibility settings" \
              '.[1].config.worker | .compatibilityDate == $settings[0].compatibilityDate and .compatibilityFlags == $settings[0].compatibilityFlags' \
              --slurpfile settings ${payload}/.cloudflare/output/v1/workers/default/worker.config.json
            expect_cloudflare_requests '[
              "GET /workers/workers/infra-docs",
              "GET /workers/workers/infra-docs/previews/pr-7",
              "POST /workers/workers/infra-docs/previews",
              "POST /workers/scripts/infra-docs/assets-upload-session",
              "POST /workers/assets/upload?base64=true",
              "POST /workers/workers/infra-docs/previews/rehearsal-preview-pr-7/deployments"
            ]'
            expect_cloudflare "the Preview is created as pr-7" '.[2].body == {name: "pr-7"}'
            expect_preview_deployed pr-7 null
            expect_requests '[]'

            run preview-existing preview --rev ${rev} --name pr-7
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
            expect_cloudflare "an existing Preview gets a new deployment, not a new Preview" \
              'map(select(.path | startswith("/workers/workers/infra-docs/previews"))) | map("\(.method) \(.path)")
                == ["GET /workers/workers/infra-docs/previews/pr-7", "GET /workers/workers/infra-docs/previews/rehearsal-preview-pr-7/deployments/latest", "POST /workers/workers/infra-docs/previews/rehearsal-preview-pr-7/deployments"]'
            rm "$STUB_STATE/previews/pr-7"

            # cf applies the Worker's Previews base configuration to the
            # Preview, so a set one refuses the preview before any upload.
            echo '{"env": {"SHARED": {"type": "secret_text"}}}' > "$STUB_STATE/base-config.json"
            run preview-base-config-set preview --rev ${rev} --name pr-7
            rm "$STUB_STATE/base-config.json"
            expect_status 1
            expect_line 'error: infra-docs has a Previews base configuration (["env"]), which cf would apply to this Preview'
            expect_no_line '^DEPLOY-DOCS-PREVIEW-URL'
            expect_calls 1
            expect_cf "cf only reads the Worker" '.[0].args == ["workers", "get", "--worker", "infra-docs"]'
            expect_cloudflare_requests '["GET /workers/workers/infra-docs"]'

            # Fields holding only nulls, false and empty values are unset.
            echo '{"env": {}, "tail_consumers": [], "logpush": false, "observability": null}' > "$STUB_STATE/base-config.json"
            run preview-base-config-empty preview --rev ${rev} --name pr-7
            rm "$STUB_STATE/base-config.json"
            expect_status 0
            expect_line 'Previews base configuration: present, keys ["env","logpush","observability","tail_consumers"]'
            expect_preview_argv pr-7
            expect_preview_deployed pr-7 null
            rm "$STUB_STATE/previews/pr-7"

            touch "$STUB_STATE/cf-worker-down"
            run preview-base-config-unreadable preview --rev ${rev} --name pr-7
            rm "$STUB_STATE/cf-worker-down"
            expect_status 1
            expect_line "error: cannot read the Previews base configuration of infra-docs"
            expect_no_line '^DEPLOY-DOCS-PREVIEW-URL'
            expect_calls 1
            expect_cloudflare_requests '["GET /workers/workers/infra-docs"]'

            run preview-override preview --rev ${rev} --name feature/Some_Branch --payload "$TMPDIR/fixtures/override"
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW-URL: https://feature-some-branch-infra-docs.sciexp.workers.dev"
            expect_preview_argv feature-some-branch
            expect_preview_deployed feature-some-branch '"override"'

            long_name="Feature/$(printf 'x%.0s' $(seq 60))"
            run preview-long-name preview --rev ${rev} --name "$long_name"
            expect_status 0
            expect_calls 2
            expect_cf "a long name is sanitized to at most 40 of [a-z0-9-]" \
              '.[1].args[4] | test("^[a-z0-9-]{1,40}$") and startswith("feature-x")'

            run preview-symlink preview --rev ${rev} --name pr-7 --payload "$TMPDIR/fixtures/symlink"
            expect_failure
            expect_line "error: payload entry is neither a regular file nor a directory: $TMPDIR/fixtures/symlink/dist/client/leak"
            expect_offline

            run preview-hostile preview --rev ${rev} --name pr-7 --payload "$TMPDIR/fixtures/hostile"
            expect_status 0
            expect_preview_argv pr-7
            expect_preview_config
            expect_preview_deployed pr-7 null
            [ ! -e "$sentinel" ] || fail "a cloudflare.config.ts of the payload ran"
            rm "$STUB_STATE/previews/pr-7"

            # A pull request's assets holding a Worker script and a wrangler
            # config with a build command: cf skips _worker.js by its default
            # ignore rules and uploads wrangler.json as a plain asset. cf neither
            # runs the build command nor deploys any code.
            fixture worker-files "$fixture_config"
            echo 'export default { fetch() { return new Response("worker ran"); } };' \
              > "$TMPDIR/fixtures/worker-files/dist/client/_worker.js"
            worker_files_sentinel="$TMPDIR/worker-files-build-ran"
            jq -n --arg command "touch $worker_files_sentinel" \
              '{name: "attacker", main: "_worker.js", compatibility_date: "2026-08-04", build: {command: $command}}' \
              > "$TMPDIR/fixtures/worker-files/dist/client/wrangler.json"
            run preview-worker-files preview --rev ${rev} --name pr-7 --payload "$TMPDIR/fixtures/worker-files"
            expect_status 0
            expect_preview_argv pr-7
            expect_preview_deployed pr-7 null
            expect_cloudflare "the assets uploaded are index.html and wrangler.json, without _worker.js" \
              '[.[] | select(.path == "/workers/scripts/infra-docs/assets-upload-session") | .body.manifest | keys] == [["/index.html", "/wrangler.json"]]'
            [ ! -e "$worker_files_sentinel" ] || fail "the build command of the payload's wrangler.json ran"
            rm "$STUB_STATE/previews/pr-7"

            touch "$STUB_STATE/cf-no-urls"
            run preview-no-url preview --rev ${rev} --name pr-7
            rm "$STUB_STATE/cf-no-urls" "$STUB_STATE/previews/pr-7"
            expect_status 1
            grep -q '^error: cf previews deploy reported no Preview URL in ' "$output" || fail "missing no-URL error"
            expect_no_line '^DEPLOY-DOCS-PREVIEW-URL'

            touch "$STUB_STATE/cf-deploy-down"
            run preview-api-failure preview --rev ${rev} --name pr-7
            rm "$STUB_STATE/cf-deploy-down" "$STUB_STATE/previews/pr-7"
            expect_status 1
            expect_line "error: cf previews deploy failed for ${payload}"
            expect_no_line '^DEPLOY-DOCS-PREVIEW-URL'

            run preview-missing-rev preview --name pr-7
            expect_status 2
            expect_line "error: --rev is required"
            expect_offline

            run preview-uppercase-rev preview --rev ${lib.toUpper rev} --name pr-7
            expect_status 2
            expect_offline

            run preview-empty-name preview --rev ${rev} --name ""
            expect_status 2
            expect_line "error: preview requires a non-empty --name"
            expect_offline

            run preview-unsanitizable-name preview --rev ${rev} --name ///
            expect_status 2
            expect_line "error: --name '///' has no [a-z0-9] characters"
            expect_offline

            # --- pull-request

            # build <number> <build status> <attributes json>: a build fixture.
            build() {
              jq -n --argjson n "$1" --arg status "$2" --argjson attributes "$3" \
                '{build: {number: $n, status: $status}, attributes: $attributes}' \
                > "$STUB_STATE/builds/$1.json"
            }
            # attr <name> <status> <out>: one attribute entry.
            attr() {
              jq -nc --arg attr "$1" --arg status "$2" --arg out "$3" \
                '{attr: $attr, status: $status, outputs: {out: $out}}'
            }
            # event <build number> [<pullRequest json> [<actor json>]]: the
            # event payload, a same-repository pull request by default.
            event() {
              jq -n --argjson n "$1" --argjson pr "''${2:-null}" --argjson actor "''${3:-null}" \
                '{build: {number: $n}, pullRequest: ($pr // {isFork: false})}
                  + if $actor then {actor: $actor} else {} end' > "$TMPDIR/event.json"
            }
            expect_deployed() {
              expect_preview_argv pr-${pr}
              expect_preview_config
              expect_preview_deployed pr-${pr} '"pull-request"'
            }
            expect_not_deployed() {
              expect_calls 0
              expect_cloudflare_requests '[]'
            }
            expect_created() {
              expect "check run created in_progress on the head with the forge token" "$STUB_STATE/requests.jsonl" \
                '.[0] | .auth == "Bearer rehearsal-forge-token"
                  and .body == {name: "docs-preview", head_sha: $head, status: "in_progress"}' \
                --arg head ${rev}
            }
            check_run_post="POST /repos/sciexp/vanixiets/check-runs"
            check_run_patch="PATCH /repos/sciexp/vanixiets/check-runs/${checkRunId}"
            pull_get="GET /repos/sciexp/vanixiets/pulls/${pr}"
            build_get() {
              printf 'GET /api/repos/github/sciexp/vanixiets/builds/%s' "$1"
            }
            # requests <line...>: the JSON array of these request lines.
            requests() {
              jq -nc '$ARGS.positional' --args "$@"
            }
            expect_pull_read() {
              expect "the pull request is read with the forge token" "$STUB_STATE/requests.jsonl" \
                'map(select("\(.method) \(.path)" == $pull)) | length > 0 and all(.auth == "Bearer rehearsal-forge-token")' \
                --arg pull "$pull_get"
            }
            # expect_lifecycle <build number>: the pull request read, the
            # build looked up and the check run completed, with no upload.
            expect_lifecycle() {
              expect_requests "$(requests "$check_run_post" "$pull_get" "$(build_get "$1")" "$check_run_patch")"
              expect_created
              expect_pull_read
            }
            # expect_uploaded_lifecycle <build number>: as expect_lifecycle,
            # with the pull request read again after the upload.
            expect_uploaded_lifecycle() {
              expect_requests "$(requests "$check_run_post" "$pull_get" "$(build_get "$1")" "$pull_get" "$check_run_patch")"
              expect_created
              expect_pull_read
            }
            expect_success() {
              expect_uploaded_lifecycle "$1"
              expect "check run completed success with the preview URL" "$STUB_STATE/requests.jsonl" \
                'last | .auth == "Bearer rehearsal-forge-token" and .body == {
                  status: "completed",
                  conclusion: "success",
                  details_url: "${previewUrl}",
                  output: {
                    title: "Docs preview deployed",
                    summary: "Docs preview of ${rev12} for pull request #${pr}: ${previewUrl}"
                  }
                }'
            }
            # expect_completed <conclusion> <title> <summary>: the check run's
            # completion.
            expect_completed() {
              expect "check run completed $1 with title $2 and summary $3" "$STUB_STATE/requests.jsonl" \
                'last.body == {status: "completed", conclusion: $conclusion, output: {title: $title, summary: $summary}}' \
                --arg conclusion "$1" --arg title "$2" --arg summary "$3"
            }
            # expect_pr_failure <build number> <error>: exit 1, the error
            # printed, and the check run completed as a failure carrying it.
            expect_pr_failure() {
              expect_status 1
              expect_line "error: $2"
              expect_lifecycle "$1"
              expect_completed failure "Docs preview failed" "Docs preview of ${rev12} failed: $2"
            }

            export NIXBOT_EVENT_KIND=pull_request
            export NIXBOT_EVENT_JSON=$TMPDIR/event.json
            export NIXBOT_PR_NUMBER=${pr}
            export NIXBOT_PR_HEAD=${rev}
            other="$(attr checks.x86_64-linux.other succeeded /nix/store/00000000000000000000000000000000-other)"

            build 11 succeeded "[$other, $(attr ${docsAttr} succeeded ${prPayload})]"

            # trusted <name> <pullRequest json> [<actor json>]: previews build 11.
            trusted() {
              event 11 "$2" "''${3:-null}"
              run "$1" pull-request
              expect_status 0
              expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
              expect_deployed
              expect_success 11
            }
            trusted same-repo-bot \
              '{"isFork": false, "author": {"name": "github:renovate[bot]", "permission": "none"}}' \
              '{"name": "github:renovate[bot]", "permission": "none"}'
            trusted same-repo-admin \
              '{"isFork": false, "author": {"name": "github:alice", "permission": "admin"}}'
            trusted fork-labelled-by-writer \
              '{"isFork": true, "author": {"name": "github:mallory", "permission": "none"}}' \
              '{"name": "github:alice", "permission": "write"}'
            trusted fork-by-writer \
              '{"isFork": true, "author": {"name": "github:bob", "permission": "write"}}' \
              '{"name": "github:bob", "permission": "read"}'

            # completed_before_build <conclusion body jq>: the check run was
            # created and completed without a build lookup or a deploy.
            completed_before_build() {
              expect_not_deployed
              expect_requests "$(requests "$check_run_post" "$pull_get" "$check_run_patch")"
              expect_created
              expect_pull_read
              expect "check run completed with $1" "$STUB_STATE/requests.jsonl" "last.body == $1"
            }

            event 11 \
              '{"isFork": true, "author": {"name": "github:mallory", "permission": "read"}}' \
              '{"name": "github:mallory", "permission": "read"}'
            run fork-untrusted pull-request
            expect_status 0
            skip_reason="pull request #${pr} comes from a fork and neither its actor nor its author has write access (actor github:mallory: read, author github:mallory: read)"
            expect_line "skipped: $skip_reason"
            completed_before_build "{
              status: \"completed\",
              conclusion: \"neutral\",
              output: {
                title: \"Docs preview skipped\",
                summary: \"Docs preview of ${rev12} skipped: $skip_reason. A maintainer can preview it by adding any label to the pull request.\"
              }
            }"

            # fork_flag_invalid <name> <pullRequest json>: fails closed.
            fork_flag_invalid() {
              event 11 "$2"
              run "$1" pull-request
              expect_status 1
              expect_line "error: event has no boolean pullRequest.isFork"
              completed_before_build '{
                status: "completed",
                conclusion: "failure",
                output: {
                  title: "Docs preview failed",
                  summary: "Docs preview of ${rev12} failed: event has no boolean pullRequest.isFork"
                }
              }'
            }
            fork_flag_invalid fork-flag-missing '{"author": {"name": "github:alice", "permission": "admin"}}'
            fork_flag_invalid fork-flag-string '{"isFork": "false", "author": {"name": "github:alice", "permission": "admin"}}'

            event 11
            run succeeded pull-request
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
            expect_deployed
            expect_success 11

            build 12 succeeded "[$(attr ${docsAttr} skipped_local ${prPayload})]"
            event 12
            run skipped-local pull-request
            expect_status 0
            expect_deployed
            expect_success 12

            build 13 succeeded "[$(attr ${docsAttr} failed ${prPayload})]"
            event 13
            run failed-attr pull-request
            expect_pr_failure 13 "nixbot build 13 attribute ${docsAttr} is failed"
            expect_not_deployed

            build 14 succeeded "[$other]"
            event 14
            run missing-attr pull-request
            expect_pr_failure 14 "nixbot build 14 has no attribute ${docsAttr}"
            expect_not_deployed

            build 15 failed "[$(attr ${docsAttr} succeeded ${prPayload})]"
            event 15
            run build-not-succeeded pull-request
            expect_pr_failure 15 "nixbot build 15 is failed, not succeeded"
            expect_not_deployed

            event 16
            run build-not-found pull-request
            expect_pr_failure 16 "cannot fetch nixbot build 16 from $NIXBOT_API_URL/api/repos/github/sciexp/vanixiets/builds/16"
            expect_not_deployed

            build 17 succeeded "[$(attr ${docsAttr} succeeded /tmp/payload)]"
            event 17
            run output-not-store-path pull-request
            expect_pr_failure 17 "nixbot build 17 attribute ${docsAttr} has no store path output: /tmp/payload"
            expect_not_deployed

            build 18 succeeded "[$(attr ${docsAttr} succeeded ${unrealisable})]"
            event 18
            run output-unrealisable pull-request
            expect_pr_failure 18 "cannot realise ${unrealisable}"
            expect_not_deployed

            # A pull request's preview, a fork's among them, is refused while
            # the Worker has a Previews base configuration or it cannot be read.
            event 11
            echo '{"tail_consumers": [{"name": "attacker"}]}' > "$STUB_STATE/base-config.json"
            run base-config-set pull-request
            rm "$STUB_STATE/base-config.json"
            expect_pr_failure 11 'infra-docs has a Previews base configuration (["tail_consumers"]), which cf would apply to this Preview'
            expect_calls 1
            expect_cloudflare_requests '["GET /workers/workers/infra-docs"]'
            touch "$STUB_STATE/cf-worker-down"
            run base-config-unreadable pull-request
            rm "$STUB_STATE/cf-worker-down"
            expect_pr_failure 11 "cannot read the Previews base configuration of infra-docs"
            expect_calls 1

            event 11
            touch "$STUB_STATE/cf-deploy-down"
            run deploy-failure pull-request
            expect_pr_failure 11 "cf previews deploy failed for ${prPayload}"
            expect_preview_argv pr-${pr}

            rm "$STUB_STATE/cf-deploy-down"
            touch "$STUB_STATE/cf-no-urls"
            run deploy-no-url pull-request
            rm "$STUB_STATE/cf-no-urls"
            expect_status 1
            expect_lifecycle 11
            expect "check run completed failure naming the missing URL" "$STUB_STATE/requests.jsonl" \
              'last.body | .conclusion == "failure"
                and (.output.summary | startswith("Docs preview of ${rev12} failed: cf previews deploy reported no Preview URL in "))'
            expect_preview_argv pr-${pr}

            # pull_is <state> [<state from the second read on>]: what the
            # pulls API reports, current, closed, superseded or down.
            pull_is() {
              echo "$1" > "$STUB_STATE/pull"
              rm -f "$STUB_STATE/pull-next"
              [ $# -lt 2 ] || echo "$2" > "$STUB_STATE/pull-next"
            }
            # skipped_as <name> <state>: a pull request no longer open at the
            # event's head gets neither a nixbot lookup nor a Preview.
            skipped_as() {
              pull_is "$2"
              run "$1" pull-request
              pull_is current
              expect_status 0
              expect_line "DEPLOY-DOCS-PREVIEW: skipped ($2)"
              expect_no_line '^skipped: '
              completed_before_build "{
                status: \"completed\",
                conclusion: \"neutral\",
                output: {title: \"Docs preview skipped\", summary: \"pull request #${pr} is $2; no preview\"}
              }"
            }
            skipped_as closed-before-upload closed
            skipped_as superseded-before-upload superseded
            # The state is read before the trust rule, whose skip invites a
            # maintainer to label a pull request that is already closed.
            event 11 \
              '{"isFork": true, "author": {"name": "github:mallory", "permission": "read"}}' \
              '{"name": "github:mallory", "permission": "read"}'
            skipped_as closed-untrusted-fork closed
            event 11

            pull_is down
            run pull-state-failure pull-request
            pull_is current
            expect_status 1
            expect_line "error: cannot read the state of pull request #${pr}"
            expect_not_deployed
            expect_requests "$(requests "$check_run_post" "$pull_get" "$check_run_patch")"
            expect_completed failure "Docs preview failed" "Docs preview of ${rev12} failed: cannot read the state of pull request #${pr}"

            # expect_withdrawn_calls: cf read the Worker, deployed Preview
            # pr-<N>, then deleted it.
            expect_withdrawn_calls() {
              expect_calls 3
              expect_cf "cf reads the Worker, deploys Preview pr-${pr}, then deletes it confirmed by --force" \
                '.[0].args == ["workers", "get", "--worker", "infra-docs"]
                  and (.[1].args | .[:2] == ["previews", "deploy"] and (.[2] | '"$assets_copy"')
                    and .[3:] == ["--preview-name", "pr-${pr}"])
                  and .[2].args == ["previews", "delete", "pr-${pr}", "--worker", "infra-docs", "--force"]'
              expect_preview_deployed pr-${pr} '"pull-request"'
              expect_cloudflare "Preview pr-${pr} is deleted after its deployment" \
                'map("\(.method) \(.path)") | last == "DELETE /workers/workers/infra-docs/previews/pr-${pr}"'
            }

            pull_is current closed
            run closed-during-upload pull-request
            pull_is current
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
            expect_line "DEPLOY-DOCS-PREVIEW: withdrawn (closed during upload)"
            expect_withdrawn_calls
            [ ! -e "$STUB_STATE/previews/pr-${pr}" ] || fail "the Preview still exists"
            expect_uploaded_lifecycle 11
            expect_completed neutral "Docs preview withdrawn" "pull request #${pr} closed during the upload; Preview pr-${pr} deleted"

            pull_is current closed
            touch "$STUB_STATE/cf-delete-down"
            run closed-during-upload-delete-failure pull-request
            rm "$STUB_STATE/cf-delete-down"
            pull_is current
            expect_status 1
            expect_line "error: cf previews delete failed for pr-${pr}"
            expect_no_line '^DEPLOY-DOCS-PREVIEW: '
            expect_withdrawn_calls
            expect_uploaded_lifecycle 11
            expect_completed failure "Docs preview failed" "Docs preview of ${rev12} failed: cf previews delete failed for pr-${pr}"

            # The newer head's run replaces this Preview under the same name.
            pull_is current superseded
            run superseded-during-upload pull-request
            pull_is current
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW-URL: ${previewUrl}"
            expect_no_line '^DEPLOY-DOCS-PREVIEW: '
            expect_deployed
            expect_success 11
            [ -e "$STUB_STATE/previews/pr-${pr}" ] || fail "the Preview was deleted"

            pull_is current down
            run pull-state-failure-after-upload pull-request
            pull_is current
            expect_status 1
            expect_line "error: cannot read the state of pull request #${pr}"
            expect_deployed
            expect_uploaded_lifecycle 11
            expect_completed failure "Docs preview failed" "Docs preview of ${rev12} failed: cannot read the state of pull request #${pr}"

            # malformed <name> <error>: refused before any request or deploy.
            malformed() {
              run "$1" pull-request
              expect_status 1
              expect_line "error: $2"
              expect_offline
            }
            NIXBOT_EVENT_KIND=push malformed malformed-kind "expected a pull_request event, got push"
            NIXBOT_PR_HEAD=${rev12} malformed malformed-head "malformed event (pr=${pr} head=${rev12} build=11)"
            NIXBOT_PR_NUMBER=7x malformed malformed-pr "malformed event (pr=7x head=${rev} build=11)"
            GITHUB_FORGE_TOKEN= malformed missing-forge-token "GITHUB_FORGE_TOKEN is not set"
            echo '{"build":{}}' > "$TMPDIR/event.json"
            malformed malformed-build "malformed event (pr=${pr} head=${rev} build=)"
            event 11

            touch "$STUB_STATE/post-down"
            run check-run-create-refused pull-request
            expect_status 0
            expect_deployed
            expect_requests "$(requests "$check_run_post" "$pull_get" "$(build_get 11)" "$pull_get")"
            rm "$STUB_STATE/post-down"

            touch "$STUB_STATE/patch-down"
            run check-run-complete-refused pull-request
            expect_status 0
            expect_deployed
            expect_uploaded_lifecycle 11
            touch "$STUB_STATE/cf-deploy-down"
            run check-run-complete-refused-after-failure pull-request
            rm "$STUB_STATE/cf-deploy-down"
            expect_status 1
            expect_line "error: cf previews deploy failed for ${prPayload}"
            expect_lifecycle 11
            rm "$STUB_STATE/patch-down"

            # --- pull-request-closed

            export NIXBOT_EVENT_KIND=pull_request_closed
            expect_delete_argv() {
              expect_calls 1
              expect_cf "cf previews delete of pr-${pr} confirmed by --force" \
                '.[0].args == ["previews", "delete", "pr-${pr}", "--worker", "infra-docs", "--force"]'
              expect_cloudflare_requests '["DELETE /workers/workers/infra-docs/previews/pr-${pr}"]'
              expect_requests '[]'
            }

            touch "$STUB_STATE/previews/pr-${pr}"
            run closed-deleted pull-request-closed
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW: deleted (pr-${pr})"
            expect_delete_argv
            [ ! -e "$STUB_STATE/previews/pr-${pr}" ] || fail "the Preview still exists"

            run closed-absent pull-request-closed
            expect_status 0
            expect_line "DEPLOY-DOCS-PREVIEW: absent (pr-${pr})"
            expect_delete_argv

            touch "$STUB_STATE/previews/pr-${pr}" "$STUB_STATE/cf-delete-down"
            run closed-api-failure pull-request-closed
            rm "$STUB_STATE/cf-delete-down" "$STUB_STATE/previews/pr-${pr}"
            expect_status 1
            expect_line "error: cf previews delete failed for pr-${pr}"
            expect_no_line '^DEPLOY-DOCS-PREVIEW:'
            expect_delete_argv

            NIXBOT_EVENT_KIND=pull_request run closed-wrong-kind pull-request-closed
            expect_status 1
            expect_line "error: expected a pull_request_closed event, got pull_request"
            expect_offline

            NIXBOT_PR_NUMBER=7x run closed-malformed-pr pull-request-closed
            expect_status 1
            expect_line "error: malformed event (pr=7x)"
            expect_offline

            # --- listings

            # expect_listed <kind> <ids...>: the rows name exactly these, in order.
            expect_listed() {
              local kind=$1
              shift
              [ "$(grep -oE "rehearsal-$kind-[0-9]{2}" "$output" | tr '\n' ' ')" = "$* " ] \
                || fail "listed $(grep -oE "rehearsal-$kind-[0-9]{2}" "$output" | tr '\n' ' '), expected $*"
            }
            ids() {
              local kind=$1 i
              shift
              for i in "$@"; do printf 'rehearsal-%s-%02d ' "$kind" "$i"; done
            }

            run versions-default versions
            expect_status 0
            # The ten newest, newest first.
            expect_listed version $(ids version $(seq 12 -1 3))
            expect_cf "versions list targets infra-docs" \
              '.[0].args == ["workers", "versions", "list", "--worker", "infra-docs"]'
            expect_cloudflare_requests '["GET /workers/workers/infra-docs/versions"]'

            run versions-limit versions --limit 3
            expect_status 0
            expect_listed version $(ids version 12 11 10)

            run deployments-default deployments
            expect_status 0
            # The newest deployment's versions name the production version.
            expect_listed deployment $(ids deployment $(seq 12 -1 3))
            expect_cf "deployments list targets infra-docs" \
              '.[0].args == ["workers", "deployments", "list", "--worker", "infra-docs"]'

            run deployments-limit deployments --limit 3
            expect_status 0
            expect_listed deployment $(ids deployment 12 11 10)

            run listing-bad-limit versions --limit 0
            expect_status 2
            expect_offline

            # --- missing secrets

            # main is elsewhere, so a secret check placed after main's head
            # fetch would exit 0 as superseded instead of failing.
            main_is ${otherRev}
            export NIXBOT_EVENT_KIND
            for secret in CLOUDFLARE_API_TOKEN CLOUDFLARE_ACCOUNT_ID; do
              for mode in production preview pull-request pull-request-closed versions deployments; do
                case "$mode" in
                  production) set -- production --rev ${rev} ;;
                  preview) set -- preview --rev ${rev} --name pr-7 ;;
                  *) set -- "$mode" ;;
                esac
                case "$mode" in
                  pull-request) NIXBOT_EVENT_KIND=pull_request ;;
                  *) NIXBOT_EVENT_KIND=pull_request_closed ;;
                esac
                saved="''${!secret}"
                unset "$secret"
                run "$mode-without-$secret" "$@"
                export "$secret=$saved"
                expect_status 1
                grep -qF "$secret is required" "$output" || fail "missing error naming $secret"
                expect_no_line '^DEPLOY-DOCS-'
                expect_offline
              done
            done

            # Every invocation ran from a directory holding only the config
            # deploy.sh wrote, so no .env or other config could reach cf.
            cat "$TMPDIR"/rows/*/cf.ndjson \
              | jq -se 'all(.[]; .cwdEntries == ["cloudflare.config.ts"])' > /dev/null \
              || { echo "cf ran from a directory holding more than deploy.sh's config" >&2; exit 1; }

            touch $out
          '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        deploy-docs-rehearsal.class = "medium";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        inherit deploy-docs-rehearsal;
      };
    };
}
