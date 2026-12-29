"""People with a browser and a passkey each, for modules/vm-tests/rauthy.nix.

`browser.py serve <chromium> [argument…]` keeps the browser and its people and
listens on 127.0.0.1:7000; `browser.py run <expression>` evaluates one Python
expression there, prints its value as JSON, and fails with the traceback and
the text of the person's page. The people are `Person` objects in `people`,
made by name on first use: `browser.py run "ada.sign_in()"`.
"""

import builtins
import json
import os
import re
import sys
import traceback
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

ISSUER = "https://auth.example.org/auth/v1"
APP = "https://app.example.org"
APPS_DOMAIN = os.environ.get("APPS_DOMAIN", "example.org")


def at(client):
    """Where an app of web.py is."""
    return f"https://{client}.{APPS_DOMAIN}/{client}"


class Person:
    """One browser profile with one virtual passkey device."""

    def __init__(self, browser):
        self.context = browser.new_context(locale="en-US")
        self.page = self.context.new_page()
        self.page.set_default_timeout(8000)
        self.devtools = self.context.new_cdp_session(self.page)
        self.devtools.send("WebAuthn.enable")
        self.devices = []
        self.other_device()

    # The devices that hold passkeys.

    def other_device(self):
        """Take another device to hand; the ones before stay, but take no part."""
        options = {
            "protocol": "ctap2",
            "transport": "usb",
            "hasResidentKey": True,
            "hasUserVerification": True,
            "isUserVerified": True,
            "automaticPresenceSimulation": True,
        }
        for device in self.devices:
            self.devtools.send(
                "WebAuthn.setAutomaticPresenceSimulation", {"authenticatorId": device, "enabled": False}
            )
        added = self.devtools.send("WebAuthn.addVirtualAuthenticator", {"options": options})
        self.devices.append(added["authenticatorId"])

    def lose_first_device(self):
        self.devtools.send("WebAuthn.removeVirtualAuthenticator", {"authenticatorId": self.devices.pop(0)})

    def lose_passkeys(self):
        for device in self.devices:
            self.devtools.send("WebAuthn.clearCredentials", {"authenticatorId": device})

    # The page.

    def button(self, text):
        return self.page.locator("button:visible", has_text=re.compile(rf"^\s*{text}\s*$")).first

    def text(self):
        return self.page.inner_text("body")

    def see(self, pattern):
        """Wait until the page's text matches, and return the match."""
        self.page.wait_for_function(
            "pattern => new RegExp(pattern).test(document.body.innerText)", arg=pattern
        )
        return re.search(pattern, self.text()).group(0)

    def forget(self):
        """End every session this browser knows, as a new visit does."""
        self.context.clear_cookies()
        self.page.goto("about:blank")

    # The account.

    def register(self, email):
        self.page.goto(f"{ISSUER}/users/register")
        self.page.locator("input[name=email]").fill(email)
        self.page.locator("input[name=given_name]").fill(email.split("@")[0].capitalize())
        with self.page.expect_response(lambda r: r.request.method == "POST" and "/users/register" in r.url) as sent:
            self.button("Register").click()
        return sent.value.status

    def passkey_from_link(self, link, name="phone"):
        self.page.goto(link)
        self.button("Passkey").click()
        self.page.locator("input:visible").first.fill(name)
        with self.page.expect_response(re.compile("/webauthn/register/finish")) as done:
            self.button("Register").click()
        return done.value.status

    def add_passkey(self, name="phone", another=False):
        """On the account page, after a sign-in; `another` puts it on a second device."""
        self.button("MFA").click()
        self.button("Register New Passkey").click()
        if another:
            # The first passkey has to agree.
            self.button("Authenticate").click()
            self.page.locator("input:visible").last.wait_for()
            self.other_device()
        self.page.locator("input:visible").last.fill(name)
        with self.page.expect_response(re.compile("/webauthn/register/finish")) as done:
            self.page.get_by_role("button", name="Register", exact=True).click()
        return done.value.status

    def sign_in(self, how="Passkey"):
        """Open the account page and sign in with one press of a button; nothing is typed."""
        self.forget()
        self.page.goto(f"{ISSUER}/account")
        self.button(how).click()
        self.button("MFA").wait_for()

    def refused(self, how):
        """The same, where the sign-in must fail."""
        self.forget()
        self.page.goto(f"{ISSUER}/account")
        self.button(how).click()
        self.page.wait_for_timeout(3000)
        if self.button("MFA").count():
            raise AssertionError("signed in")
        return self.text()

    def ask_for_link(self, email):
        """Ask for a new link on the sign-in page, as somebody without a passkey.

        The page offers it only after a wrong password, though nobody has one.
        """
        self.forget()
        self.page.goto(f"{ISSUER}/account")
        self.page.locator("input:visible").first.fill(email)
        self.button("Login").click()
        self.page.locator("input[type=password]:visible").fill("anything")
        self.button("Login").click()
        ask = self.page.locator("button:visible", has_text=re.compile("forgot|reset|request", re.I)).first
        ask.wait_for()
        with self.page.expect_response(re.compile("/users/request_reset")) as sent:
            ask.click()
            self.page.wait_for_timeout(500)
            again = self.page.locator("button:visible", has_text=re.compile("request|reset", re.I))
            if again.count():
                again.first.click()
        return sent.value.status

    # Requests of the page's own kind, with its session.

    def id(self):
        return self.do("GET", "/oidc/sessioninfo")["user_id"]

    def api(self, method, path, body=None):
        """Status and answer of a request the signed-in page could make."""
        return self.page.evaluate(
            """async ([url, method, body]) => {
                const stored = localStorage.getItem('sct') || '';
                const answer = await fetch(url, {
                    method,
                    headers: {'content-type': 'application/json', 'x-csrf-token': stored.slice(41, -43)},
                    body: body === null ? undefined : JSON.stringify(body),
                });
                const text = await answer.text();
                try { return [answer.status, JSON.parse(text)]; } catch { return [answer.status, text]; }
            }""",
            [f"{ISSUER}{path}", method, body],
        )

    def do(self, method, path, body=None):
        status, answer = self.api(method, path, body)
        if status >= 300:
            raise AssertionError(f"{method} {path}: {status} {answer}")
        return answer

    def user(self, email):
        return next((user for user in self.do("GET", "/users") if user["email"] == email), None)

    def delete_passkeys(self, email):
        user = self.user(email)["id"]
        for key in self.do("GET", f"/users/{user}/webauthn"):
            self.do("DELETE", f"/users/{user}/webauthn/delete/{key['name']}", {})

    def set_password(self, email, password):
        """As an administrator, for somebody else."""
        user = self.do("GET", f"/users/{self.user(email)['id']}")
        keep = ("email", "given_name", "language", "roles", "groups", "enabled", "email_verified")
        body = {key: user.get(key) for key in keep}
        return self.api("PUT", f"/users/{user['id']}", body | {"password": password})

    def from_other_page(self, page, path, way):
        """POST to a path of the server from another page this browser has open, by "form" or "fetch".

        The status, and whether the browser sent the session along.
        """
        tab = self.context.new_page()
        tab.goto(page)
        posts, cookies = [], {}

        def asked(event):
            if event["request"]["method"] == "POST":
                posts.append(event["requestId"])

        def added(event):
            headers = {name.lower(): value for name, value in event["headers"].items()}
            cookies[event["requestId"]] = headers.get("cookie", "")

        devtools = self.context.new_cdp_session(tab)
        devtools.on("Network.requestWillBeSent", asked)
        devtools.on("Network.requestWillBeSentExtraInfo", added)
        devtools.send("Network.enable")
        with tab.expect_response(lambda r: r.request.method == "POST" and r.url == ISSUER + path) as sent:
            tab.evaluate(
                """([url, way]) => {
                    if (way == 'fetch') {
                        const body = new URLSearchParams();
                        fetch(url, {method: 'POST', mode: 'no-cors', credentials: 'include', body}).catch(() => {});
                        return;
                    }
                    const form = document.createElement('form');
                    form.method = 'POST';
                    form.action = url;
                    document.body.append(form);
                    form.submit();
                }""",
                [ISSUER + path, way],
            )
        # The browser reports the headers it added itself some time later.
        tab.wait_for_timeout(500)
        tab.close()
        carried = any("__Host-RauthySession=" in cookies.get(request, "") for request in posts)
        return [sent.value.status, carried]

    # Passwords.

    def password_from_link(self, link, password):
        """Send what the form behind a link sends, past the page's own check."""
        self.page.goto(link)
        user, identifier = re.search(r"/users/(\w+)/reset/(\w+)", link).groups()
        return self.page.evaluate(
            """async ([url, body]) => {
                const page = document.documentElement.innerHTML;
                const token = page.match(/csrf_token"?\\s*:\\s*"([^"]+)"/);
                const answer = await fetch(url, {
                    method: 'PUT',
                    headers: {'content-type': 'application/json', 'x-pwd-csrf-token': token ? token[1] : ''},
                    body: JSON.stringify(body),
                });
                return [answer.status, await answer.text()];
            }""",
            [f"{ISSUER}/users/{user}/reset", {"password": password, "magic_link_id": identifier}],
        )

    def password_on_account_page(self, password):
        """Press "Convert Account", which the page refuses, then ask the server itself."""
        self.button("Password").click()
        self.button("Convert Account").click()
        for field in self.page.locator("input[type=password]:visible").all():
            field.fill(password)
        self.button("Save").click()
        self.see("Invalid Input|follow the password policy")
        proof = self.page.evaluate(
            """async url => {
                const stored = localStorage.getItem('sct') || '';
                const post = async (step, body) => {
                    const answer = await fetch(`${url}/${step}`, {
                        method: 'POST',
                        headers: {'content-type': 'application/json', 'x-csrf-token': stored.slice(41, -43)},
                        body: JSON.stringify(body),
                    });
                    const text = await answer.text();
                    if (!answer.ok) throw new Error(`${step}: ${answer.status} ${text}`);
                    return JSON.parse(text);
                };
                const start = await post('start', {purpose: 'PasswordNew'});
                const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(start.rcr.publicKey);
                const credential = await navigator.credentials.get({publicKey});
                return (await post('finish', {code: start.code, data: credential.toJSON()})).code;
            }""",
            f"{ISSUER}/users/{self.id()}/webauthn/auth",
        )
        body = {"given_name": "Ada", "password_new": password, "mfa_code": proof}
        return self.api("PUT", f"/users/{self.id()}/self", body)

    def join(self, email, groups):
        """As an administrator, put somebody into these groups and no other."""
        user = self.do("GET", f"/users/{self.user(email)['id']}")
        keep = ("email", "given_name", "language", "roles", "enabled", "email_verified")
        self.do("PUT", f"/users/{user['id']}", {key: user.get(key) for key in keep} | {"groups": groups})

    def sign_out(self):
        """On the server's own page."""
        self.page.goto(f"{ISSUER}/oidc/logout")
        self.button("Logout").click()
        self.page.wait_for_url(lambda url: "/oidc/logout" not in url)

    # An app.

    def app(self, client="app", press="Passkey", **parameters):
        """Sign in to an app; `press` is the button expected on the way.

        With None there is no button, and the passkey must not be asked for: the
        virtual device would answer unseen.
        """
        asked = []
        listen = lambda request: "/webauthn" in request.url and asked.append(request.url)  # noqa: E731
        self.page.on("request", listen)
        self.page.goto(f"{at(client)}/login?{urllib.parse.urlencode(parameters)}")
        if press:
            self.button(press).click()
        self.page.wait_for_url(re.compile(f"^{at(client)}/callback"))
        self.page.remove_listener("request", listen)
        if asked and not press:
            raise AssertionError(f"asked for the passkey: {asked}")
        return json.loads(self.text())

    def app_asks(self, client="app", **parameters):
        """The text of the page an app's sign-in stops at."""
        self.page.goto(f"{at(client)}/login?{urllib.parse.urlencode(parameters)}")
        self.page.wait_for_timeout(2000)
        return self.text()

    def app_sign_out(self, client="app"):
        self.page.goto(f"{at(client)}/logout")
        self.page.wait_for_url(f"https://{client}.{APPS_DOMAIN}/bye")

    def signed_in_at(self, client):
        """Whether the app itself still has this browser signed in."""
        return self.page.goto(f"{at(client)}/me").status == 200

    def shown_at(self, url):
        """The addresses of colors, tab icon and mark that Rauthy's sign-in page at `url` asks for."""
        self.page.goto(url)
        self.page.wait_for_selector(".logo img")
        return self.page.evaluate("""() => ({
            colors: document.querySelector('link[rel=stylesheet][href*="/theme/"]').href,
            icon: document.querySelector('link[rel=icon]').href,
            mark: document.querySelector('.logo img').src,
        })""")

    def open(self, url):
        answer = self.page.goto(url)
        return [answer.status, self.text()]


class People(dict):
    def __init__(self, browser):
        super().__init__()
        self.browser = browser

    def __missing__(self, name):
        if hasattr(builtins, name) or not name.isalpha() or not name.islower():
            raise KeyError(name)
        self[name] = Person(self.browser)
        return self[name]


def serve(executable, arguments):
    from playwright.sync_api import sync_playwright

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=executable, args=arguments)
        people = People(browser)

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, format, *args):
                pass

            def do_POST(self):
                expression = self.rfile.read(int(self.headers["Content-Length"])).decode()
                try:
                    status, answer = 200, json.dumps(eval(expression, {"APP": APP, "ISSUER": ISSUER, "AT": at}, people))
                except Exception:
                    status, answer = 500, traceback.format_exc()
                    for name, person in people.items():
                        if expression.startswith(name):
                            answer += f"--- {name}: {person.page.url}\n{person.text()[:2000]}"
                self.send_response(status)
                self.end_headers()
                self.wfile.write(answer.encode())

        # One thread, as Playwright's synchronous interface asks.
        HTTPServer(("127.0.0.1", 7000), Handler).serve_forever()


def run(expression):
    try:
        with urllib.request.urlopen("http://127.0.0.1:7000", data=expression.encode(), timeout=120) as answer:
            print(answer.read().decode())
    except urllib.error.HTTPError as error:
        sys.exit(f"{expression}\n{error.read().decode()}")


if __name__ == "__main__":
    if sys.argv[1] == "serve":
        serve(sys.argv[2], sys.argv[3:])
    else:
        run(sys.argv[2])
