# The cases of modules/vm-tests/rauthy.nix, which puts the functions they use
# (browse, mailed, link, configure, …) before them. `browse` evaluates an
# expression over the people of browser.py.

PASSWORD = "Correct-Horse-7-Battery"
UPSTREAM = {
    "name": "Upstream",
    "typ": "custom",
    "enabled": True,
    "issuer": "https://accounts.example.net",
    "authorization_endpoint": "https://accounts.example.net/authorize",
    "token_endpoint": f"{PROVIDER}/token",
    "userinfo_endpoint": f"{PROVIDER}/userinfo",
    "jwks_endpoint": f"{PROVIDER}/jwks",
    "use_pkce": True,
    "client_secret_basic": True,
    "client_secret_post": False,
    "auto_onboarding": True,
    "auto_link": False,
    "hide_login": False,
    "client_id": "rauthy",
    "client_secret": "unused",
    "scope": "openid profile email",
}


def newest_link(address: str) -> str:
    link = r"https://\S+/reset/\S+"
    text = mailed(address, link)
    assert "choose Passkey" in text, f"the mail does not say to choose the passkey: {text}"
    return re.findall(link, text)[0]


def refused_password(answer: Any) -> None:
    status, text = answer
    assert status == 400 and "password" in str(text).lower(), f"a password was not refused: {answer}"


with subtest("1. without mail, the administrator registers a passkey through the printed link"):
    first = link("root@example.org")
    refused_password(browse(f"root.password_from_link({first!r}, {PASSWORD!r})"))
    assert browse(f"root.passkey_from_link({first!r})") == 201
    browse("root.sign_in()")
    accounts = browse("[user['email'] for user in root.do('GET', '/users')]")
    assert accounts == ["root@example.org"], f"accounts after the first start: {accounts}"
    names = browse("[key['name'] for key in root.do('GET', '/api_keys')['keys']]")
    assert names == [], f"API keys after the first start: {names}"

with subtest("2. registration: closed it refuses; open, a person registers and signs in without typing"):
    status, _ = browse("ada.open(ISSUER + '/users/register')")
    assert status == 404, f"closed registration shows its page: {status}"
    # Closed for a provider's new people too, as long as the provider does not
    # make accounts by itself, which is a switch of its own.
    upstream_person("ida@example.net")
    closed = UPSTREAM | {"name": "Closed", "auto_onboarding": False}
    provider = browse(f"root.do('POST', '/providers/create', {closed!r})['id']")
    browse("ida.refused('Closed')")
    assert browse("root.user('ida@example.net')") is None, "a provider made an account while registration was closed"
    browse(f"root.do('DELETE', '/providers/{provider}')")
    configure("open")
    assert browse("ada.register('ada@example.org')") == 204
    invitation = newest_link("ada@example.org")
    refused_password(browse(f"ada.password_from_link({invitation!r}, {PASSWORD!r})"))
    assert browse(f"ada.passkey_from_link({invitation!r})") == 201
    claims = browse("ada.app()['claims']")
    assert (claims["email"], claims["amr"]) == ("ada@example.org", ["mfa"]), claims
    ada = claims["sub"]
    browse("ada.app_sign_out()")
    assert browse("ada.app()['claims']['sub']") == ada, "another account after signing in again"

with subtest("3. every way to a password is refused by the server"):
    browse("ada.sign_in()")
    refused_password(browse(f"ada.password_on_account_page({PASSWORD!r})"))
    browse("root.sign_in()")
    refused_password(browse(f"root.set_password('ada@example.org', {PASSWORD!r})"))
    assert browse("ada.do('GET', '/users/' + ada.id())['account_type']") == "passkey"

with subtest("4a. an account of an upstream provider adds a passkey and signs in with it alone"):
    browse(f"root.do('POST', '/providers/create', {UPSTREAM!r})['name']")
    upstream_person("gina@example.net")
    # The older session of case 5: begun through the provider, before the passkey.
    claims = browse("ginatwo.app(press='Upstream')['claims']")
    assert (claims["email"], claims["amr"]) == ("gina@example.net", ["pwd"]), claims
    browse("gina.sign_in('Upstream')")
    assert browse("gina.add_passkey()") == 201
    browse("gina.sign_in()")

with subtest("5. what an app learns, and how it demands a fresh passkey"):
    # `amr` says that the account has a passkey. For a session begun before it
    # had one it says so too, although no passkey was used in that session.
    before = browse("ginatwo.app(press=None)['claims']")
    assert before["amr"] == ["mfa"], f"amr of a session older than the passkey: {before}"
    page = browse("ginatwo.app_asks('strict')")
    assert '"client": "strict"' in page, f"force_mfa judges the session now, not the account: {page}"
    time.sleep(2)
    browse("gina.sign_in()")
    after = browse("ginatwo.app(press=None)['claims']")
    assert after["auth_time"] > before["auth_time"], (
        f"auth_time does not follow a sign-in elsewhere: {before['auth_time']}, {after['auth_time']}"
    )
    # An older session never answers `prompt=login`; the passkey does.
    page = browse("ginatwo.app_asks(prompt='login')")
    assert "Passkey" in page and "claims" not in page, page
    asked = int(time.time())
    time.sleep(1)
    fresh = browse("gina.app(prompt='login')['claims']")
    assert fresh["amr"] == ["mfa"] and fresh["auth_time"] >= asked, f"asked at {asked}: {fresh}"
    # force_mfa: an account without a passkey is not admitted.
    upstream_person("hans@example.net")
    browse("hans.app(press='Upstream')")
    page = browse("hans.app_asks('strict')")
    assert "claims" not in page, f"force_mfa admitted an account without a passkey: {page}"
    assert browse("ada.app('strict', press=None)['client']") == "strict"

with subtest("4b. a lost passkey: the provider is no way back, an administrator is"):
    upstream_person("gina@example.net")
    browse("gina.lose_passkeys()")
    browse("gina.refused('Upstream')")
    browse("root.delete_passkeys('gina@example.net')")
    mailed("gina@example.net", "removed by an administrator")
    browse("gina.sign_in('Upstream')")
    browse("ada.lose_passkeys()")
    browse("ada.refused('Passkey')")
    browse("root.delete_passkeys('ada@example.org')")
    browse("ada.ask_for_link('ada@example.org')")
    again = newest_link("ada@example.org")
    assert again != invitation, "the old link was mailed again"
    assert browse(f"ada.passkey_from_link({again!r})") == 201
    assert browse("ada.app()['claims']['sub']") == ada, "another account after the new passkey"

with subtest("4c. a second passkey is a way back that needs nobody"):
    browse("ada.sign_in()")
    assert browse("ada.add_passkey('laptop', another=True)") == 201
    browse("ada.lose_first_device()")
    browse("ada.sign_in()")

with subtest("6. one sign-in opens a second app, and nothing of one app works at the other"):
    browse("ada.forget()")
    mine = browse("ada.app()['token']")
    theirs = browse("ada.app('other', press=None)")
    assert theirs["claims"]["sub"] == ada and theirs["claims"]["aud"] == "other", theirs
    for client, token, accepted in (("app", mine, True), ("other", mine, False), ("app", theirs["token"], False)):
        _, answer = browse(f"ada.open(AT('{client}') + '/accept?token={token}')")
        assert json.loads(answer)["accepted"] == accepted, f"a token at {client}: {answer}"

    def redeemed(client: str, **more: str) -> int:
        """The status when a new code for `app` is redeemed by an app, with a secret."""
        held = browse("ada.app(press=None, hold=1)")
        query = urllib.parse.urlencode(held | more)
        return json.loads(browse(f"ada.open(AT('{client}') + '/redeem?{query}')")[1])["status"]

    assert redeemed("app") == 200
    assert redeemed("other") >= 400, "another app redeemed the code"
    assert redeemed("other", secret="app") >= 400, "another app redeemed the code with a borrowed secret"
    assert redeemed("app", secret="other") >= 400, "the secret of another app was accepted"
    page = browse("ada.app_asks(redirect_uri=AT('other') + '/callback')")
    assert "code" not in json.loads(page) if page.startswith("{") else True, page
    assert browse("ada.page.url").startswith("https://auth.example.org/"), "sent to another app's address"

with subtest("6a. signing out ends the sessions in every app, and nobody else's"):
    browse("root.sign_in()")
    browse("root.app(press=None)")
    for sign_out in ("ada.sign_out()", "ada.app_sign_out()"):
        browse("ada.app(press=None)" if browse("ada.signed_in_at('app')") else "ada.app()")
        browse("ada.app('other', press=None)")
        assert browse("[ada.signed_in_at('app'), ada.signed_in_at('other')]") == [True, True]
        browse(sign_out)
        assert browse("[ada.signed_in_at('app'), ada.signed_in_at('other')]") == [False, False], sign_out
        assert "claims" not in browse("ada.app_asks('other')"), "the server still has the session"
    assert browse("root.signed_in_at('app')"), "somebody else was signed out"

with subtest("6b. an app for some people admits those an administrator put into its group"):
    browse("ada.app()")
    page = browse("ada.app_asks('closed')")
    assert "Missing group assignment" in page, f"admitted without the group: {page}"
    browse("root.sign_in()")
    browse("root.join('ada@example.org', ['closed:member'])")
    claims = browse("ada.app('closed', press=None, scope='openid groups')['claims']")
    assert (claims["sub"], claims["groups"]) == (ada, ["closed:member"]), claims
    assert "groups" not in browse("ada.app('other', press=None, scope='openid groups')['claims']")
    browse("root.join('ada@example.org', [])")
    page = browse("ada.app_asks('closed')")
    assert "Missing group assignment" in page, f"admitted after leaving the group: {page}"
    # What the group does not do: end a session the app has already.
    assert browse("ada.signed_in_at('closed')")

with subtest("7. sessions outlast a restart"):
    restart()
    assert browse("ada.app(press=None)['claims']['sub']") == ada

with subtest("8. a forged address does not reach the server"):
    forged_address_is_ignored()

with subtest("9. deletions are recorded, and a backup brings back people, apps and keys"):
    token = browse("ada.app(press=None)['token']")
    browse("root.sign_in()")
    old_copy = backup(lambda: browse("root.do('POST', '/backup')"))
    # Refused requests must not look like deletions.
    assert browse(f"hans.api('DELETE', '/users/{ada}')")[0] in (401, 403)
    hans = browse("root.user('hans@example.net')['id']")
    gina = browse("root.user('gina@example.net')['id']")
    browse(f"root.do('DELETE', '/users/{hans}')")
    browse("gina.sign_in('Upstream')")
    browse(f"gina.do('DELETE', '/users/{gina}/self/delete')")
    recorded = {line.split()[1]: line for line in deletions(0)}
    assert set(recorded) == {hans, gina}, f"recorded deletions: {recorded}"
    assert "by administrator:" in recorded[hans] and "by owner:" in recorded[gina], recorded
    assert all(line.endswith(" gone") for line in recorded.values()), recorded
    record_deletions()
    refuses_a_broken_copy()
    assert browse("ada.app(press=None)['claims']['sub']") == ada, "the former database is not in use"
    lose_state()
    forget_journal()
    output = restore(old_copy)
    assert "Invalidate All Sessions" in output, output
    assert f"{hans} by administrator: IS BACK as hans@example.net" in output, output
    assert f"{gina} by owner: IS BACK as gina@example.net" in output, output
    browse("root.sign_in()")
    assert browse("ada.app(press=None)['claims']['sub']") == ada, "the copy holds ada's session"
    browse("root.do('DELETE', '/sessions')")
    page = browse("ada.app_asks()")
    assert "claims" not in page, f"a session outlasted its end: {page}"
    assert browse("ada.app()['claims']['sub']") == ada
    browse("root.sign_in()")
    _, answer = browse(f"ada.open(APP + '/verify?token={token}')")
    assert json.loads(answer)["sub"] == ada, f"an earlier token no longer verifies: {answer}"

with subtest("10. a second encryption key, another cluster secret and a removed app"):
    configure("rotated")
    browse("root.sign_in()")
    keys = browse("root.do('GET', '/encryption/keys')")
    assert keys["active"] == "k2" and set(keys["keys"]) == {"k1", "k2"}, keys
    browse("root.do('POST', '/encryption/migrate', {'key_id': 'k2'})")
    browse("ada.sign_in()")
    assert browse("ada.app(press=None)['claims']['sub']") == ada
    page = browse("ada.app_asks('other')")
    assert "claims" not in page, f"a removed app still signs people in: {page}"
    new_copy = backup(lambda: browse("root.do('POST', '/backup')"))
    # An administrator made since that copy.
    eve = {"email": "eve@example.org", "given_name": "Eve", "language": "en", "roles": ["rauthy_admin"], "groups": []}
    browse(f"root.do('POST', '/users', {eve!r})")
    # The copy made under the first key, while the second is active.
    restore(old_copy)
    browse("root.sign_in()")
    assert browse("root.user('eve@example.org')") is None
    # She is gone, and knows why.
    mailed("eve@example.org", r"restored a backup of auth.example.org on the server \(done\)")
    browse("ada.sign_in()")
    assert browse("ada.app(press=None)['claims']['sub']") == ada
    # The list beside this copy is from before it was made.
    refused = server.fail(command(f"restore {new_copy} 2>&1"))
    assert "is older than the copy" in refused and "--without-deletions" in refused, refused
    restore(f"--without-deletions {new_copy}")
    browse("root.sign_in()")
    browse("ada.sign_in()")
    assert browse("ada.app(press=None)['claims']['sub']") == ada
