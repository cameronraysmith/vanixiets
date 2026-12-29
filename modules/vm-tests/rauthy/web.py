"""Apps, each at an address of its own, and an OpenID provider for modules/vm-tests/rauthy.nix.

modules/vm-tests/matrix-public-paths.nix uses the provider too.

web.py app <port> <issuer> <secrets directory> [<domain>]
    The app <client> is at https://<client>.<domain>, by default example.org.
    /<client>/login?…     sends the browser to the issuer, with the query's
                          parameters added; `hold=1` keeps the code unredeemed
    /<client>/callback    redeems the code, checks signature, issuer, audience
                          and nonce, and shows the ID token's claims
    /<client>/me          whom the app has signed in in this browser, or 401
    /<client>/redeem?…    redeems a held code as <client>, or with the secret of
                          the app `secret`; shows the status
    /<client>/accept?token=…
                          whether <client> takes an ID token for its own
    /<client>/backchannel-logout
                          ends the session the server's signed message names
    /<client>/seen        the headers the app received
    /<client>/logout      sends the browser to the issuer's sign-out
    /verify?token=…       checks an earlier ID token against today's keys
web.py provider <port> <issuer>
    signs everybody in as the person named by the last /person?email=…, whose
    claims include a `preferred_username` given there
"""

import base64
import hashlib
import http.cookies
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

    def answer(self, status, body, location=None, cookie=None):
        data = json.dumps(body).encode()
        self.send_response(status)
        if location:
            self.send_header("Location", location)
        if cookie:
            self.send_header("Set-Cookie", f"session={cookie}; Path=/; Secure; HttpOnly")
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


def app(issuer, directory, domain="example.org"):
    pending = {}
    signed_in = {}
    # The sessions of each app: {(client, sid): sub}.
    live = {}

    def discovery():
        with urllib.request.urlopen(f"{issuer}/.well-known/openid-configuration", timeout=20) as answer:
            return json.load(answer)

    def verify(token, **options):
        key = jwt.PyJWKClient(discovery()["jwks_uri"]).get_signing_key_from_jwt(token)
        # The clocks of two machines differ a little.
        return jwt.decode(token, key.key, algorithms=["EdDSA"], issuer=discovery()["issuer"], leeway=10, **options)

    def redeem(client, code, verifier, redirect, secret=None):
        secret = pathlib.Path(directory, f"client-{secret or client}").read_text().strip()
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
            origin = f"https://{client}.{domain}"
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
                live[client, claims["sid"]] = claims["sub"]
                shown = {"client": client, "token": tokens["id_token"], "claims": claims}
                return self.answer(200, shown, cookie=claims["sid"])
            if action == "me":
                cookies = http.cookies.SimpleCookie(self.headers.get("Cookie", ""))
                person = live.get((client, cookies["session"].value)) if "session" in cookies else None
                return self.answer(200 if person else 401, {"sub": person})
            if action == "seen":
                return self.answer(200, {name.lower(): value for name, value in self.headers.items()})
            if action == "accept":
                try:
                    verify(query["token"], audience=client)
                except jwt.InvalidAudienceError:
                    return self.answer(200, {"accepted": False})
                return self.answer(200, {"accepted": True})
            if action == "redeem":
                status, _ = redeem(client, **query)
                return self.answer(200, {"status": status})
            if action == "logout":
                parameters = {
                    "id_token_hint": signed_in.pop(client),
                    "post_logout_redirect_uri": f"{origin}/bye",
                }
                target = discovery()["end_session_endpoint"]
                return self.answer(302, {}, f"{target}?{urllib.parse.urlencode(parameters)}")
            raise ValueError(action)

        def do_POST(self):
            client, action = [part for part in self.path.split("/") if part]
            form = self.rfile.read(int(self.headers["Content-Length"])).decode()
            try:
                message = verify(dict(urllib.parse.parse_qsl(form))["logout_token"], audience=client)
                if action != "backchannel-logout" or not message["events"] or "nonce" in message:
                    raise ValueError(message)
            except Exception as error:
                return self.answer(400, {"error": repr(error)})
            for key, person in list(live.items()):
                if key == (client, message.get("sid")) or (key[0], person) == (client, message.get("sub")):
                    del live[key]
            self.answer(200, {})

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
        named = {name: person[name] for name in ("preferred_username",) if name in person}
        return named | {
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
