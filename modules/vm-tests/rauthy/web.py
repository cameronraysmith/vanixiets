"""Three apps and an OpenID provider for modules/vm-tests/rauthy.nix.

web.py app <port> <issuer> <origin> <secrets directory>
    /<client>/login?…     sends the browser to the issuer, with the query's
                          parameters added; `hold=1` keeps the code unredeemed
    /<client>/callback    redeems the code, checks signature, issuer, audience
                          and nonce, and shows the ID token's claims
    /<client>/redeem?…    redeems a held code as <client>; shows the status
    /<client>/logout      sends the browser to the issuer's sign-out
    /verify?token=…       checks an earlier ID token against today's keys
web.py provider <port> <issuer>
    signs everybody in as the person named by the last /person?email=…
"""

import base64
import hashlib
import json
import pathlib
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa


class Handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def answer(self, status, body, location=None):
        data = json.dumps(body).encode()
        self.send_response(status)
        if location:
            self.send_header("Location", location)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        try:
            self.get([part for part in url.path.split("/") if part], query)
        except Exception as error:
            self.answer(500, {"error": repr(error)})


def app(issuer, origin, directory):
    pending = {}
    signed_in = {}

    def discovery():
        with urllib.request.urlopen(f"{issuer}/.well-known/openid-configuration", timeout=20) as answer:
            return json.load(answer)

    def verify(token, **options):
        key = jwt.PyJWKClient(discovery()["jwks_uri"]).get_signing_key_from_jwt(token)
        return jwt.decode(token, key.key, algorithms=["EdDSA"], issuer=discovery()["issuer"], **options)

    def redeem(client, code, verifier, redirect):
        secret = pathlib.Path(directory, f"client-{client}").read_text().strip()
        form = {
            "grant_type": "authorization_code",
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirect,
            "client_id": client,
            "client_secret": secret,
        }
        request = urllib.request.Request(
            discovery()["token_endpoint"], data=urllib.parse.urlencode(form).encode()
        )
        try:
            with urllib.request.urlopen(request, timeout=20) as answer:
                return answer.status, json.load(answer)
        except urllib.error.HTTPError as error:
            return error.code, json.loads(error.read())

    class App(Handler):
        def get(self, path, query):
            if path == ["verify"]:
                claims = verify(query["token"], options={"verify_aud": False, "verify_exp": False})
                return self.answer(200, claims)
            client, action = path
            redirect = f"{origin}/{client}/callback"
            if action == "login":
                hold = query.pop("hold", None)
                verifier = secrets.token_urlsafe(48)
                state, nonce = secrets.token_urlsafe(16), secrets.token_urlsafe(16)
                pending[state] = (verifier, nonce, hold)
                challenge = hashlib.sha256(verifier.encode()).digest()
                parameters = {
                    "client_id": client,
                    "redirect_uri": redirect,
                    "response_type": "code",
                    "scope": "openid profile email",
                    "state": state,
                    "nonce": nonce,
                    "code_challenge": base64.urlsafe_b64encode(challenge).rstrip(b"=").decode(),
                    "code_challenge_method": "S256",
                } | query
                target = discovery()["authorization_endpoint"]
                return self.answer(302, {}, f"{target}?{urllib.parse.urlencode(parameters)}")
            if action == "callback":
                if "code" not in query:
                    return self.answer(400, query)
                verifier, nonce, hold = pending.pop(query["state"])
                if hold:
                    return self.answer(200, {"code": query["code"], "verifier": verifier, "redirect": redirect})
                status, tokens = redeem(client, query["code"], verifier, redirect)
                if status != 200:
                    return self.answer(status, tokens)
                claims = verify(tokens["id_token"], audience=client)
                if claims["nonce"] != nonce:
                    raise ValueError("another nonce")
                signed_in[client] = tokens["id_token"]
                return self.answer(200, {"client": client, "token": tokens["id_token"], "claims": claims})
            if action == "redeem":
                status, _ = redeem(client, query["code"], query["verifier"], query["redirect"])
                return self.answer(200, {"status": status})
            if action == "logout":
                parameters = {
                    "id_token_hint": signed_in.pop(client),
                    "post_logout_redirect_uri": f"{origin}/bye",
                }
                target = discovery()["end_session_endpoint"]
                return self.answer(302, {}, f"{target}?{urllib.parse.urlencode(parameters)}")
            raise ValueError(action)

        def do_GET(self):
            if self.path.split("?")[0] == "/bye":
                return self.answer(200, {"bye": True})
            super().do_GET()

    return App


def provider(issuer):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    algorithm = jwt.algorithms.RSAAlgorithm
    public = json.loads(algorithm.to_jwk(key.public_key())) | {"kid": "1", "use": "sig", "alg": "RS256"}
    codes = {}
    person = {"email": "nobody@example.net"}

    def claims():
        email = person["email"]
        return {
            "sub": hashlib.sha256(email.encode()).hexdigest(),
            "email": email,
            "email_verified": True,
            "given_name": email.split("@")[0].capitalize(),
        }

    class Provider(Handler):
        def get(self, path, query):
            if path == ["person"]:
                person.update(query)
                return self.answer(200, person)
            if path == ["authorize"]:
                code = secrets.token_urlsafe(16)
                codes[code] = query
                back = urllib.parse.urlencode({"code": code, "state": query["state"]})
                separator = "&" if "?" in query["redirect_uri"] else "?"
                return self.answer(302, {}, query["redirect_uri"] + separator + back)
            if path == ["jwks"]:
                return self.answer(200, {"keys": [public]})
            if path == ["userinfo"]:
                return self.answer(200, claims())
            raise ValueError(path)

        def do_POST(self):
            form = self.rfile.read(int(self.headers["Content-Length"])).decode()
            request = codes.pop(dict(urllib.parse.parse_qsl(form))["code"])
            now = int(time.time())
            token = claims() | {
                "iss": issuer,
                "aud": request["client_id"],
                "iat": now,
                "exp": now + 300,
                "nonce": request.get("nonce", ""),
            }
            signed = jwt.encode(token, key, "RS256", {"kid": "1"})
            self.answer(
                200,
                {"access_token": "unused", "token_type": "Bearer", "expires_in": 300, "id_token": signed},
            )

    return Provider


if __name__ == "__main__":
    role, port, *rest = sys.argv[1:]
    handler = {"app": app, "provider": provider}[role](*rest)
    ThreadingHTTPServer(("127.0.0.1", int(port)), handler).serve_forever()
