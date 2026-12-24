marker="$(date -u +%FT%TZ) mode=$mode tip=$tip rev=$rev dist=$dist skip=${skips#,} select=$((t1 - t0))s"
marker="$marker realise=$rr/$((t2 - t1))s activate=$ar/$((t3 - t2))s nix=$(nix-store --version | awk '{print $NF}') P=${path:-none}"
echo "$marker" >>"$L/setup.log"
[ -z "$N" ] || session_start_notice "$N" "$marker" "$(notice_kind "$H")" "$(notice_error "$L/run.log" "$b0")" "$L"
warm_dev_shells "${SANDBOX_CLONE:-}" "${W[@]}"
exit 0
