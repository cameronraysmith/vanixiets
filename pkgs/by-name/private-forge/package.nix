# A git forge over HTTP that refuses an anonymous read, for the checks and the
# runtime test of the source setting. `private-forge <port> <directory>
# <token>` serves the bare repositories in the directory to a client whose
# password is the token, and answers any other 401.
{
  lib,
  writers,
  gitMinimal,
}:
(writers.writePython3Bin "private-forge" { flakeIgnore = [ "E501" ]; } ''
  import base64
  import gzip
  import os
  import subprocess
  import sys
  from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

  port, root, token = int(sys.argv[1]), sys.argv[2], sys.argv[3]
  SERVICE = "git-upload-pack"


  class Forge(BaseHTTPRequestHandler):
      def answer(self, status, body=b"", **headers):
          self.send_response(status)
          for name, value in headers.items():
              self.send_header(name.replace("_", "-"), value)
          self.send_header("Content-Length", str(len(body)))
          self.end_headers()
          self.wfile.write(body)

      def refused(self):
          scheme, _, credential = self.headers.get("Authorization", "").partition(" ")
          if scheme == "Basic" and base64.b64decode(credential).decode().partition(":")[2] == token:
              return False
          self.answer(401, WWW_Authenticate='Basic realm="forge"')
          return True

      def upload_pack(self, path, *args, stdin=b""):
          repository = os.path.join(root, os.path.basename(path))
          return subprocess.run(
              ["${gitMinimal}/bin/git", "-c", "safe.directory=*", "upload-pack", "--stateless-rpc", *args, repository],
              input=stdin, stdout=subprocess.PIPE, check=True, env={**os.environ, "GIT_PROTOCOL": self.headers.get("Git-Protocol", "")},
          ).stdout

      def do_GET(self):
          path, _, query = self.path.partition("?")
          if self.refused():
              return
          if not path.endswith("/info/refs") or query != f"service={SERVICE}":
              self.answer(404)
              return
          refs = self.upload_pack(path.removesuffix("/info/refs"), "--advertise-refs")
          body = b"001e# service=git-upload-pack\n0000" + refs
          self.answer(200, body, Content_Type=f"application/x-{SERVICE}-advertisement", Cache_Control="no-cache")

      def do_POST(self):
          request = self.rfile.read(int(self.headers.get("Content-Length", 0)))
          if self.refused():
              return
          if self.headers.get("Content-Encoding") == "gzip":
              request = gzip.decompress(request)
          body = self.upload_pack(self.path.removesuffix(f"/{SERVICE}"), stdin=request)
          self.answer(200, body, Content_Type=f"application/x-{SERVICE}-result", Cache_Control="no-cache")


  ThreadingHTTPServer(("", port), Forge).serve_forever()
'').overrideAttrs
  {
    meta = {
      description = "Serve git repositories over HTTP to clients with a token, for tests";
      license = lib.licenses.asl20;
      mainProgram = "private-forge";
    };
  }
