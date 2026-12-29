"""One step of a person at a browser, for modules/vm-tests/gitea-sign-in.nix.

`browser.py <person> <step> [argument…]` prints the step's result as JSON. The
person's cookies stay in $HOME/<person>.json, their Kanidm password is in
$HOME/passwords/<person>, and no step prints a password. A step that fails
ends with the page's address and text.
"""

import hashlib
import io
import json
import os
import pathlib
import sys

from PIL import Image
from playwright.sync_api import sync_playwright

GITEA = "https://git.scientistexperience.net"
KANIDM = "https://accounts.scientistexperience.net"
HOME = pathlib.Path(os.environ["HOME"])


def settle(page, person):
    """Go through Kanidm's pages until it refuses, or sends the browser on."""
    for _ in range(12):
        page.wait_for_load_state()
        if not page.url.startswith(KANIDM):
            return "sent on"
        text = page.inner_text("body")
        if "Access Denied" in text:
            return "refused"
        if page.locator("h2:has-text('Applications')").count():
            return "applications"
        address = page.url
        if page.locator("form[action='/ui/login/begin']").count():
            page.fill("#username", person)
            page.click("form[action='/ui/login/begin'] button")
        elif page.locator("form[action='/ui/login/pw']").count():
            page.fill("#password", (HOME / "passwords" / person).read_text().strip())
            page.click("form[action='/ui/login/pw'] button")
        elif page.locator("form[action='/ui/oauth2/consent']").count():
            page.click("form[action='/ui/oauth2/consent'] button")
        else:
            raise RuntimeError("no page of Kanidm that this test knows")
        page.wait_for_function(
            "([address, text]) => location.href !== address || document.body.innerText !== text",
            arg=[address, text],
        )
    raise RuntimeError("Kanidm did not come to an end")


def signed_in_as(page):
    """The name of the Gitea account this browser is signed in to, or None."""
    page.goto(f"{GITEA}/user/settings")
    field = page.locator("input#username")
    return field.get_attribute("value") if field.count() else None


def password(page, person, account, file):
    """Sign in to Gitea with an account's password, which a file holds."""
    page.goto(f"{GITEA}/user/login")
    page.fill("#user_name", account)
    page.fill("#password", pathlib.Path(file).read_text().strip())
    page.click("form[action='/user/login'] button[type=submit]")
    page.wait_for_url(lambda url: "/user/login" not in url)
    return signed_in_as(page)


def link(page, person):
    """Link Kanidm to the account on Gitea's page of security settings."""
    before = linked(page)
    page.click("div.ui.dropdown:has(a[href='/user/oauth2/kanidm'])")
    page.click("a.item[href='/user/oauth2/kanidm']")
    ended = settle(page, person)
    path = page.url.removeprefix(GITEA)
    return {"before": before, "kanidm": ended, "path": path, "links": linked(page)}


def linked(page):
    """The sources the security page lists as linked to the account."""
    page.goto(f"{GITEA}/user/settings/security")
    titles = page.locator(".item:has(button[data-url*='account_link']) .item-title")
    return sorted(title.strip() for title in titles.all_inner_texts())


def unlink(page, person, source):
    """Remove one linked source on the security page."""
    page.goto(f"{GITEA}/user/settings/security")
    page.click(f".item:has(.item-title:text-is('{source}')) button[data-url*='account_link']")
    with page.expect_response(lambda response: "account_link" in response.url):
        page.click(".ok.button:visible")
    return linked(page)


def cards(page, person):
    """The cards on Kanidm's page of applications, and whether each has a picture."""
    page.goto(f"{KANIDM}/ui/apps")
    assert settle(page, person) == "applications"
    page.wait_for_load_state("networkidle")
    found = {}
    for card in page.locator(".card").all():
        picture = card.locator("img")
        found[card.inner_text().strip()] = {
            "picture": picture.get_attribute("src"),
            "sha256": hashlib.sha256(page.request.get(f"{KANIDM}{picture.get_attribute('src')}").body()).hexdigest(),
            "drawn": picture.evaluate("image => image.complete && image.naturalWidth > 0"),
            "goes to": card.locator("a").get_attribute("href"),
        }
    return found


def shades(page, person, directory):
    """The page's shade and the Matrix logo's darkest and lightest, for each
    setting of the browser. Each page is kept as a picture."""
    cards(page, person)
    found = {}
    for setting in ("light", "dark"):
        page.emulate_media(color_scheme=setting)
        page.goto(f"{KANIDM}/ui/apps")
        page.wait_for_load_state("networkidle")
        page.screenshot(path=f"{directory}/{setting}.png")
        logo = page.locator(".card", has_text="Matrix").locator("img").screenshot()
        shade = Image.open(io.BytesIO(logo)).convert("L")
        found[setting] = {"page": shade.getpixel((1, 1)), "logo": shade.getextrema()}
    return found


def authorize(page, person, *queries):
    """What Kanidm answers a signed-in person to each authorization request."""
    cards(page, person)
    answers = []
    for query in queries:
        page.goto(f"{KANIDM}/ui/oauth2?{query}")
        if page.locator("form[action='/ui/oauth2/consent']").count():
            answers.append("asks")
        else:
            answers.append("refused" if "Access Denied" in page.inner_text("body") else "error")
    return answers


def card(page, person):
    """Click the card named Gitea, and say where that ends."""
    cards(page, person)
    with page.expect_popup() as opened:
        page.locator(".card", has_text="Gitea").locator("a").click()
    tab = opened.value
    ended = settle(tab, person)
    return {"kanidm": ended, "path": tab.url.removeprefix(GITEA), "account": signed_in_as(tab)}


def button(page, person):
    """Sign in with the button on Gitea's own page, and say where that ends."""
    page.goto(f"{GITEA}/user/login")
    offered = [a.get_attribute("href") for a in page.locator("#external-login-navigator a").all()]
    page.click("#external-login-navigator a[href='/user/oauth2/kanidm']")
    ended = settle(page, person)
    path = page.url.removeprefix(GITEA)
    return {"offered": sorted(offered), "kanidm": ended, "path": path, "account": signed_in_as(page)}


def register(page, person, name):
    """Ask for a new account past the page that links one, and give the status."""
    page.goto(f"{GITEA}/user/link_account")
    answer = page.request.post(
        f"{GITEA}/user/link_account_signup",
        form={"user_name": name, "email": f"{name}@example.org", "password": "", "retype": ""},
        headers={"Origin": GITEA, "Sec-Fetch-Site": "same-origin"},
    )
    return {"path": page.url.removeprefix(GITEA), "status": answer.status, "account": signed_in_as(page)}


def main():
    executable, spki, person, step, *arguments = sys.argv[1:]
    cookies = HOME / f"{person}.json"
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            executable_path=executable,
            args=[
                "--no-sandbox",
                "--disable-gpu",
                "--disable-dev-shm-usage",
                f"--ignore-certificate-errors-spki-list={spki}",
            ],
        )
        context = browser.new_context(locale="en-US", storage_state=cookies if cookies.exists() else None)
        context.set_default_timeout(15000)
        page = context.new_page()
        steps = {f.__name__: f for f in (password, link, unlink, cards, shades, authorize, card, button, register)}
        try:
            print(json.dumps(steps[step](page, person, *arguments)))
        except Exception as error:
            pages = "".join(f"\n--- {tab.url}\n{tab.inner_text('body')[:1500]}" for tab in context.pages)
            sys.exit(f"{person} {step}: {error}{pages}")
        context.storage_state(path=cookies)


main()
