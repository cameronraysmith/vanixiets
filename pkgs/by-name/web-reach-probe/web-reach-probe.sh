# web-reach-probe <config.json> <out.prom>
#
# Asks two things at once, and writes one file when both are answered:
# - every site for a page its visitors rely on, by the name and the address
#   that a visitor's resolver gives, with the certificate checked. What was
#   wrong goes to the journal. A site with an `authority`, the file of a root
#   that alone may have signed it, gets no expiry time, because such
#   certificates last for hours;
# - every mesh-only service for what a stranger gets. `refused` is a 403 whose
#   body is the configured refusal, `served` any other HTTP answer. No answer
#   shows nothing about who may reach the service, so it is `none` and never
#   counts as a refusal.
config=$1
out=$2
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

jq -ej .refusal "$config" >"$scratch/refusal"
read -ra public_resolvers < <(jq -er '.publicResolvers | join(" ")' "$config")

# The next resolver is asked when one gives no address. dig writes its errors
# among the answers, as comments with a colon.
addresses() { # <record type> <name> <resolver>...
  local type=$1 name=$2 resolver found
  shift 2
  for resolver in "$@"; do
    found=$(dig +short +time=3 +tries=1 "@$resolver" "$type" "$name" 2>/dev/null | grep -E '^([0-9.]+|[0-9a-f:]+)$' || true)
    if [ -n "$found" ]; then
      echo "$found"
      return
    fi
  done
}

visit() { # <name> <path> <text> <authority or nothing> <resolver>...
  local name=$1 path=$2 text=$3 authority=$4 dir=$scratch/$1 address answer='' expires wrong=''
  shift 4
  address=$(addresses A "$name" "$@")
  if [ -z "$address" ]; then
    address=$(addresses AAAA "$name" "$@")
  fi
  address=${address%%$'\n'*}

  if [ -z "$address" ]; then
    wrong="no resolver gave an address"
  elif ! answer=$(curl --silent --show-error --noproxy '*' --max-time 10 --output "$dir/page" \
    --write-out '%{http_code}\n%{certs}' ${authority:+--cacert "$authority"} \
    --resolve "$name:443:$address" "https://$name$path" 2>"$dir/error"); then
    wrong=$(<"$dir/error")
  elif [ "${answer%%$'\n'*}" != 200 ]; then
    wrong="status ${answer%%$'\n'*}"
  elif ! grep -qF -- "$text" "$dir/page"; then
    wrong="status 200 without the text: $text"
  fi

  if [ -n "$wrong" ]; then
    echo "https://$name$path at ${address:-no address}: $wrong"
  elif [ -z "$authority" ]; then
    # The site's own certificate comes first in the chain.
    expires=${answer#*$'\n'Expire date:}
    expires=$(date -d "${expires%%$'\n'*}" +%s)
    echo "vanixiets_web_certificate_expiry_timestamp_seconds{site=\"$name\"} $expires" >"$dir/expiry"
  fi
  echo "vanixiets_web_visit_success{site=\"$name\"} $([ -z "$wrong" ] && echo 1 || echo 0)" >"$dir/visit"
}

ask() { # <name> <address>
  local name=$1 address=$2 dir=$scratch/$1 code
  if [ -z "$address" ]; then
    echo none
    return
  fi
  : >"$dir/body"
  # A stranger is answered whatever certificate he accepts.
  code=$(curl --silent --noproxy '*' --max-time 10 --output "$dir/body" --write-out '%{http_code}' \
    --resolve "$name:443:$address" --insecure "https://$name/") || true
  if [ "${code:-000}" = 000 ]; then
    echo none
  elif [ "$code" = 403 ] && cmp -s "$dir/body" "$scratch/refusal"; then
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

stranger() { # <name> <public name of its server> <its public IPv6 address>
  local name=$1 public_name=$2 ipv6=$3 dir=$scratch/$1 ipv4 record published address answer
  ipv4=$(addresses A "$public_name" "${public_resolvers[@]}")
  ipv4=${ipv4%%$'\n'*}

  answer=$(ask "$name" "$ipv4")
  one_of "vanixiets_web_reach{site=\"$name\",way=\"ipv4\"" answer "$answer" refused served none >"$dir/reach"
  answer=$(ask "$name" "[$ipv6]")
  one_of "vanixiets_web_reach{site=\"$name\",way=\"ipv6\"" answer "$answer" refused served none >>"$dir/reach"

  # Behind a proxy such as Cloudflare's the server would judge the proxy's
  # address instead of the client's.
  record=none
  published=$(addresses A "$name" "${public_resolvers[@]}" && addresses AAAA "$name" "${public_resolvers[@]}")
  if [ -n "$published" ] && [ -n "$ipv4" ]; then
    record=own
    while read -r address; do
      if [ "$address" != "$ipv4" ] && [ "$address" != "$ipv6" ]; then
        record=other
      fi
    done <<<"$published"
  fi
  one_of "vanixiets_web_reach_record{site=\"$name\"" record "$record" own other none >"$dir/record"
}

running=()
while IFS=$'\t' read -r name path text resolvers authority; do
  mkdir -p "$scratch/$name"
  read -ra resolvers <<<"$resolvers"
  visit "$name" "$path" "$text" "$authority" "${resolvers[@]}" &
  running+=("$!")
done < <(jq -r '.sites[] | [.name, .path, .text, (.resolvers | join(" ")), (.authority // "")] | join("\t")' "$config")
while IFS=$'\t' read -r name public_name ipv6; do
  mkdir -p "$scratch/$name"
  stranger "$name" "$public_name" "$ipv6" &
  running+=("$!")
done < <(jq -r '.meshOnly[] | [.name, .publicName, .publicIPv6] | join("\t")' "$config")
for pid in "${running[@]}"; do
  wait "$pid"
done

series() { # <name> <file> <help>
  echo "# HELP $1 $3"
  echo "# TYPE $1 gauge"
  find "$scratch" -mindepth 2 -name "$2" -exec cat {} +
}
{
  series vanixiets_web_visit_success visit 'Whether a visitor of the site got status 200, the expected text and a valid certificate.'
  series vanixiets_web_certificate_expiry_timestamp_seconds expiry 'Expiry time of the certificate served to a visitor of the site, as Unix time.'
  series vanixiets_web_reach reach 'Whether a client outside the mesh got this answer from a mesh-only web service over this IP version.'
  series vanixiets_web_reach_record record "Whether the public DNS record of a mesh-only web service names its own server, another address, or could not be read."
} >"$out.tmp"
mv -f -- "$out.tmp" "$out"
