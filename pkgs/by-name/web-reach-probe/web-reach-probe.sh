# web-reach-probe <config.json> <out.prom>
#
# `refused` is a 403 whose body is the configured refusal, `served` any other
# HTTP answer. No answer shows nothing about who may reach the service, so it
# is `none` and never counts as a refusal.
config=$1
out=$2
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

resolver=$(jq -er .resolver "$config")
jq -ej .refusal "$config" >"$scratch/refusal"

addresses() { # <record type> <name>
  dig +short +time=3 +tries=2 "@$resolver" "$1" "$2" 2>/dev/null | grep -E '^[0-9.]+$|:' || true
}

ask() { # <name> <address> [curl option...]
  local name=$1 address=$2 code
  shift 2
  if [ -z "$address" ]; then
    echo none
    return
  fi
  : >"$scratch/body"
  code=$(curl --silent --noproxy '*' --max-time 10 --output "$scratch/body" --write-out '%{http_code}' \
    --resolve "$name:443:$address" "$@" "https://$name/") || true
  if [ "${code:-000}" = 000 ]; then
    echo none
  elif [ "$code" = 403 ] && cmp -s "$scratch/body" "$scratch/refusal"; then
    echo refused
  else
    echo served
  fi
}

one_of() { # <series and its other labels> <label> <value that holds> <value>...
  local series=$1 label=$2 holds=$3 value
  shift 3
  for value in "$@"; do
    printf '%s,%s="%s"} %d\n' "$series" "$label" "$value" "$([ "$value" = "$holds" ] && echo 1 || echo 0)"
  done
}

while IFS=$'\t' read -r name public_name ipv6 mesh; do
  ipv4=$(addresses A "$public_name" | head -n 1)

  for way in ipv4 ipv6 mesh; do
    case $way in
      # A stranger is answered whatever certificate he accepts.
      ipv4) answer=$(ask "$name" "$ipv4" --insecure) ;;
      ipv6) answer=$(ask "$name" "[$ipv6]" --insecure) ;;
      mesh) answer=$(ask "$name" "[$mesh]") ;;
    esac
    one_of "vanixiets_web_reach{site=\"$name\",way=\"$way\"" answer "$answer" refused served none >>"$scratch/reach"
  done

  # Behind a proxy such as Cloudflare's the server would judge the proxy's
  # address instead of the client's.
  record=none
  published=$(addresses A "$name" && addresses AAAA "$name")
  if [ -n "$published" ] && [ -n "$ipv4" ]; then
    record=own
    while read -r address; do
      if [ "$address" != "$ipv4" ] && [ "$address" != "$ipv6" ]; then
        record=other
      fi
    done <<<"$published"
  fi
  one_of "vanixiets_web_reach_record{site=\"$name\"" record "$record" own other none >>"$scratch/record"
done < <(jq -r '.services[] | [.name, .publicName, .publicIPv6, .meshAddress] | @tsv' "$config")

{
  echo '# HELP vanixiets_web_reach What a mesh-only web service answered, by the way it was asked.'
  echo '# TYPE vanixiets_web_reach gauge'
  cat "$scratch/reach"
  echo "# HELP vanixiets_web_reach_record Whether a mesh-only web service's public record names its own server."
  echo '# TYPE vanixiets_web_reach_record gauge'
  cat "$scratch/record"
} >"$out.tmp"
mv -f -- "$out.tmp" "$out"
