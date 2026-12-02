# devloop-classify-builds --password-file FILE [--url URL] [--database DB]
#
# Run once on magnetite as the store's admin account, after the ci_build
# receiver has re-read the builds nixbot still keeps. Every ci_build row
# whose project is null is written again with the project its build's
# ci_attribute rows name, or `unknown` when it has none, and every other
# column unchanged. The store keeps one row per build_id and finished_at,
# so the write replaces the row. Prints the rows per project before and after.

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
}

echo "devloop-classify-builds: rows per project before"
counts
answer=$(sql '
INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "eval_duration_ms", "status", "pr_number", "branch", "project")
SELECT b."build_id", b."created_at", b."started_at", b."finished_at", b."eval_duration_ms", b."status", b."pr_number", b."branch",
       coalesce(a."project", '"'"'unknown'"'"')
FROM "ci_build" AS b
LEFT JOIN (
  SELECT "build_id", max("project") AS "project"
  FROM "ci_attribute"
  WHERE "project" IS NOT NULL
    AND "build_id" IN (SELECT "build_id" FROM "ci_build" WHERE "project" IS NULL)
  GROUP BY "build_id"
) AS a ON a."build_id" = b."build_id"
WHERE b."project" IS NULL')
printf 'devloop-classify-builds: wrote %s rows\n' "$(jq -r '.output[0].affectedrows' <<< "$answer")"
echo "devloop-classify-builds: rows per project after"
counts
