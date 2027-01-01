"""People who use ironstar, for modules/vm-tests/ironstar.nix.

The same service as ../rauthy/browser.py, whose directory is on the path, with
people who also know ironstar's pages. `at` is the address of the ironstar that
somebody uses.
"""

import base64
import hashlib
import re
import secrets
import sys
import time
import urllib.parse

import browser

MAIN = "https://ironstar.example.org"
AT_RAUTHY = re.compile(rf"^{browser.ISSUER}")


class Guest(browser.Person):
    # Signing in, giving rights.

    def enter(self, press="Passkey", at=MAIN):
        """Sign in to ironstar; `press` is Rauthy's button on the way, or None."""
        self.page.goto(f"{at}/")
        self.button("Sign in").click()
        if press:
            self.page.wait_for_url(AT_RAUTHY)
            self.button(press).click()
        self.page.wait_for_url(f"{at}/")
        return self.text()

    def codes(self, at=MAIN):
        """What the page /you shows as code: the person's number, then the accounts at Rauthy."""
        self.page.goto(f"{at}/you")
        return self.page.locator("main code").all_inner_texts()

    def called(self, at=MAIN):
        """What the account menu in the bar says of whoever is signed in."""
        self.page.goto(f"{at}/you")
        # It shows a letter, and has its name for screen readers only.
        self.page.get_by_role("button", name="Your account").click()
        return self.page.locator(".bar-who").inner_text()

    def sign_out_here(self, at=MAIN):
        """Sign out of ironstar by its account menu, and stay on the page that says so."""
        self.page.goto(f"{at}/")
        self.page.get_by_role("button", name="Your account").click()
        self.button("Sign out").click()
        self.page.wait_for_url(f"{at}/signed-out")

    def sign_out_there(self):
        """Go on from that page to Rauthy's, and sign out there too."""
        self.page.locator("a", has_text="Sign out at").click()
        self.button("Logout").click()
        self.page.wait_for_url(lambda url: "/oidc/logout" not in url)

    def ask_to_give(self, number):
        """Press Give for the right to use ironstar, up to Rauthy's page."""
        self.page.goto(f"{MAIN}/people")
        self.page.locator("tr", has_text=number).get_by_role("button", name="Give").first.click()
        self.page.wait_for_url(AT_RAUTHY)
        self.button("Passkey").wait_for()

    def prove(self):
        """Press Rauthy's button, and come back with the right given."""
        self.button("Passkey").click()
        self.page.wait_for_url(f"{MAIN}/people")
        return self.text()

    def code_for_ironstar(self):
        """Ask Rauthy what ironstar asks it before it changes a right, and keep the answer.

        ironstar refuses the answer unread, because it did not ask, so the code is still good.
        """
        verifier, nonce = secrets.token_urlsafe(48), secrets.token_urlsafe(16)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        asked = {
            "client_id": "ironstar",
            "redirect_uri": f"{MAIN}/callback",
            "response_type": "code",
            "scope": "openid",
            "state": "of-the-test",
            "nonce": nonce,
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "prompt": "login",
            "max_age": "0",
        }
        self.page.goto(f"{browser.ISSUER}/oidc/authorize?{urllib.parse.urlencode(asked)}")
        self.button("Passkey").click()
        self.page.wait_for_url(re.compile(rf"^{MAIN}/callback"))
        answer = urllib.parse.parse_qs(urllib.parse.urlsplit(self.page.url).query)
        return {"code": answer["code"][0], "verifier": verifier, "nonce": nonce}

    # Pages.

    def status(self, path="/todos", at=MAIN):
        """What ironstar answers a page of this browser that asks by itself."""
        return self.context.request.get(f"{at}{path}", max_redirects=0).status

    def read(self, path, at=MAIN):
        self.page.goto(f"{at}{path}")
        return self.text()

    def charts(self):
        """How many charts of the first dashboard the page's script has drawn."""
        self.page.goto(f"{MAIN}/dashboard")
        self.page.locator("ds-echarts canvas, ds-echarts svg").first.wait_for(timeout=30000)
        return self.page.locator("ds-echarts").count()

    def cookies(self):
        return [[cookie["name"], cookie["domain"]] for cookie in self.context.cookies()]

    # The list, on two open pages.

    def open_list(self, at=MAIN):
        self.page.goto(f"{at}/todos")
        self.page.locator("#todo-app").wait_for()

    def watch_list(self, at=MAIN):
        """Open the list on a second page, which stays open."""
        self.watching = self.context.new_page()
        self.watching.goto(f"{at}/todos")
        self.watching.locator("#todo-app").wait_for()

    def add(self, text):
        """Add an entry on the first page."""
        self.page.locator("#todo-app input[name=input]").fill(text)
        with self.page.expect_response(lambda r: r.request.method == "POST") as sent:
            self.page.get_by_role("button", name="Add").click()
        return sent.value.status

    def add_and_watch(self, text):
        """Add an entry on the first page; the seconds until the second page shows it."""
        began = time.monotonic()
        self.add(text)
        self.watching.locator("#todo-list li", has_text=text).wait_for(timeout=30000)
        return time.monotonic() - began

    def list(self, at=MAIN):
        self.open_list(at)
        return self.page.locator("#todo-list").inner_text()

    # Runs.

    def run(self, **question):
        """Ask for a run, as its page does; its name."""
        answer = self.context.request.post(f"{MAIN}/runs/api", data=question)
        return answer.json()["id"] if answer.status == 202 else answer.status

    def runs(self):
        self.page.goto(f"{MAIN}/runs")
        return self.page.locator("#runs").inner_text()


browser.Person = Guest

if __name__ == "__main__":
    browser.serve(sys.argv[1], sys.argv[2:])
