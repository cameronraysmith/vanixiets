def healthy(*parts, timeout=60):
    """The parts' own Chainsaw tests, which run the same against a real cluster."""
    # Without the last slash Chainsaw does not follow the link.
    dirs = " ".join(f"--test-dir /etc/chainsaw/{part}/" for part in parts)
    status, said = server.execute(f"cd /tmp && chainsaw test {dirs} --assert-timeout {timeout}s --no-color 2>&1")
    return status == 0, said

def assert_healthy(*parts):
    ok, said = healthy(*parts)
    print(said, flush=True)
    t.assertTrue(ok, "Chainsaw's tests failed")
    # Chainsaw also succeeds when it finds none.
    t.assertIn(f"Passed  tests {len(parts)}\n", said)
