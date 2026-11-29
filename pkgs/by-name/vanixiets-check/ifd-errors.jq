# One line per nix-eval-jobs result that failed: the attribute under
# checks.<system> and the last line of its error that says `error:`.
select(.error != null)
| "checks.\($system).\(.attr): \(.error | split("\n") | map(select(test("error:"))) | last // "")"
