# devloop-classify-builds --password-file FILE [--url URL] [--database DB]
#
# Run on magnetite as the store's admin account after each deploy that
# changes the ci_build export query, once the receiver has re-read the
# builds nixbot still keeps, with the change-flow view closed. Every
# ci_build row is written again, other columns unchanged, when its build's
# ci_attribute rows fill: project when null (`unknown` without any);
# commit_sha when null; merged_pr_number, when the row has no number, with
# the number nixbot's build carried when they were exported. pr_number
# stays nixbot's. The store keeps one row per build_id and finished_at.

url=http://127.0.0.1:4000
database=devloop
password_file=""
while [ "$#" -gt 0 ]; do
  case $1 in
    --password-file)
      password_file=$2
      shift 2
      ;;
    --url)
      url=$2
      shift 2
      ;;
    --database)
      database=$2
      shift 2
      ;;
    *)
      echo "usage: devloop-classify-builds --password-file FILE [--url URL] [--database DB]" >&2
      exit 2
      ;;
  esac
done
if [ -z "$password_file" ]; then
  echo "devloop-classify-builds: --password-file is required" >&2
  exit 2
fi

# curl's config file reads a quoted value with backslash escapes, so the
# password's backslashes and double quotes are escaped.
password=$(< "$password_file")
password=${password//\\/\\\\}
password=${password//\"/\\\"}

# sql STATEMENT: one statement as admin; prints the answer's JSON and fails
# on any status but 200 or an error in the answer.
sql() {
  local body status
  body=$(mktemp)
  status=$(printf 'user = "admin:%s"\n' "$password" |
    curl --config - --silent --show-error --max-time 300 \
      --output "$body" --write-out '%{http_code}' \
      --data-urlencode "sql=$1" "$url/v1/sql?db=$database") || {
    rm -f "$body"
    echo "devloop-classify-builds: request failed" >&2
    return 1
  }
  if [ "$status" != 200 ] || jq -e 'has("error")' "$body" > /dev/null; then
    printf 'devloop-classify-builds: HTTP %s: %s\n' "$status" "$(< "$body")" >&2
    rm -f "$body"
    return 1
  fi
  cat "$body"
  rm -f "$body"
}

counts() {
  sql 'SELECT coalesce("project", '"'"'NULL'"'"') AS "project", count(*) AS "builds" FROM "ci_build" GROUP BY 1 ORDER BY 1' |
    jq -r '.output[0].records.rows[] | "  \(.[0])\t\(.[1])"'
  sql 'SELECT count(*) - count("commit_sha"), sum(CASE WHEN "pr_number" IS NOT NULL OR "merged_pr_number" IS NOT NULL THEN 1 ELSE 0 END) FROM "ci_build"' |
    jq -r '.output[0].records.rows[] | "  without a commit\t\(.[0])\n  with a number\t\(.[1] // 0)"'
}

echo "devloop-classify-builds: rows before"
counts
answer=$(sql '
INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "eval_duration_ms", "status", "pr_number", "branch", "project", "commit_sha", "merged_pr_number")
SELECT b."build_id", b."created_at", b."started_at", b."finished_at", b."eval_duration_ms", b."status",
       b."pr_number",
       b."branch",
       coalesce(b."project", a."project", '"'"'unknown'"'"'),
       coalesce(b."commit_sha", a."commit_sha"),
       CASE WHEN b."pr_number" IS NULL THEN coalesce(b."merged_pr_number", a."pr_number") ELSE b."merged_pr_number" END
FROM "ci_build" AS b
LEFT JOIN (
  SELECT "build_id", max("project") AS "project", max("commit_sha") AS "commit_sha", max("pr_number") AS "pr_number"
  FROM "ci_attribute"
  WHERE "build_id" IN (
    SELECT "build_id" FROM "ci_build"
    WHERE "project" IS NULL OR "commit_sha" IS NULL OR ("pr_number" IS NULL AND "merged_pr_number" IS NULL))
  GROUP BY "build_id"
) AS a ON a."build_id" = b."build_id"
WHERE b."project" IS NULL
   OR (b."commit_sha" IS NULL AND a."commit_sha" IS NOT NULL)
   OR (b."pr_number" IS NULL AND b."merged_pr_number" IS NULL AND a."pr_number" IS NOT NULL)')
printf 'devloop-classify-builds: wrote %s rows\n' "$(jq -r '.output[0].affectedrows' <<< "$answer")"
echo "devloop-classify-builds: rows after"
counts
