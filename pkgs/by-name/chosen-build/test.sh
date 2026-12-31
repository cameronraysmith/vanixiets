# The cases of chosen-build, on a store of its own in the current directory.
set -euo pipefail
export CHOSEN_BUILD_STORE=$PWD/store
roots=$PWD/roots
link=$roots/production
database=$PWD/data/app.db
copies=$PWD/copies
mkdir -p "$roots" data store
failed() {
  echo "FAILED: $1" >&2
  exit 1
}
build() {
  mkdir -p "store/$1/bin"
  printf '#!/bin/sh\necho %s\n' "$1" >"store/$1/bin/app"
  chmod +x "store/$1/bin/app"
}
name() { printf %s "$CHOSEN_BUILD_STORE/$1" | sha256sum | cut -d ' ' -f 1; }
choose() {
  chosen-build choose "$link" "$1" bin/app "$database" "$copies" "$roots/$1" "$PWD/stage" >out 2>&1
}
runs() { [ "$("$link/bin/app")" = "$1" ] || failed "$2"; }
copied() { find copies -mindepth 1 -maxdepth 1 | wc -l; }

build one-app
build two-app
[ "$(chosen-build name store/one-app/bin/app)" = "$(name one-app)" ] || failed "the name is the SHA-256 of the store path"

choose "$(name one-app)" && failed "nothing is there, and it starts"
[ ! -e "$link" ] || failed "nothing matched, and there is a link"

ln -s "$PWD/store/one-app" stage
choose "$(name two-app)" && failed "another build than the named one starts"
choose "$(name one-app)" || failed "the stage's present build is not taken"
runs one-app "the named build runs"
[ ! -e copies ] || failed "there was no data, and there is a copy"

# As the units call it, whose umask is 0077.
rm "$link" && rmdir "$roots"
(umask 0077 && chosen-build keep "$roots" stage/bin/app)
[ "$(stat -c %a "$roots")" = 711 ] || failed "the program's user cannot enter the folder that keep makes"
chmod 0700 "$roots"
(umask 0077 && choose "$(name one-app)")
[ "$(stat -c %a "$roots")" = 711 ] || failed "the program's user cannot enter the folder that choose finds"
echo old >"$database"
echo log >"$database-wal"
choose "$(name one-app)"
[ ! -e copies ] || failed "the build stays, and the data is copied"

choose "$(name two-app)" || failed "without the named build the old one does not start"
runs one-app "without the named build another one runs"
grep -q "is not on this machine" out || failed "it does not say that the build is missing"
for wrong in "" "$(name two-app | cut -c 1-12)" "$CHOSEN_BUILD_STORE/two-app"; do
  choose "$wrong" && failed "'$wrong' is taken for a name"
done
runs one-app "a wrong name changes the build"

ln -sfn "$PWD/store/two-app" stage
chosen-build keep "$roots" stage/bin/app
ln -sfn "$PWD/store/one-app" stage
touch blocked
chosen-build choose "$link" "$(name two-app)" bin/app "$database" "$PWD/blocked" "$roots/$(name two-app)" >out 2>&1 ||
  failed "without a copy the old build does not start"
runs one-app "without a copy the build changes"

choose "$(name two-app)"
runs two-app "a kept build is not found once the stage has another"
[ "$(cat copies/*/app.db copies/*/app.db-wal)" = $'old\nlog' ] || failed "the data is not whole in the copy"
grep -q store out && failed "it says a store path"

# A name that leads to another build than it says.
ln -sfn "$PWD/store/two-app" "$roots/$(name one-app)"
rm stage
choose "$(name one-app)"
runs two-app "it trusts the link's name"

# The stage's link moves while the data is copied.
build moved-app
ln -sfn "$PWD/store/moved-app" stage
stage=$PWD/stage
cp() {
  ln -sfn "$CHOSEN_BUILD_STORE/one-app" "$stage"
  command cp "$@"
}
export stage && export -f cp
chosen-build choose "$link" "$(name moved-app)" bin/app "$database" "$copies" "$stage" >out 2>&1
unset -f cp
[ "$(readlink stage)" = "$PWD/store/one-app" ] || failed "the link did not move, so the case shows nothing"
runs moved-app "it starts another build than the one that it compared"
ln -sfn "$PWD/store/two-app" stage
choose "$(name two-app)"
runs two-app "it does not go back to a build that it had before"

# The name of the copy is taken by one of the same second.
taken=20000101T000000
mkdir "$copies/$taken-before-$(name one-app | cut -c 1-12)"
touch "$copies/$taken-before-$(name one-app | cut -c 1-12)/app.db"
export taken asked=$PWD/asked
date() { if [ -e "$asked" ]; then command date "$@"; else touch "$asked" && echo "$taken"; fi; }
export -f date
ln -sfn "$PWD/store/one-app" stage
choose "$(name one-app)"
unset -f date
[ -e asked ] || failed "nobody asked for the time, so the case shows nothing"
runs one-app "a build does not come when the name of its copy is taken"
ln -sfn "$PWD/store/two-app" stage
choose "$(name two-app)"
runs two-app "it does not go back to a build that it had before"

# A build that cannot read the data does not come, and leaves nothing behind.
cat >reads <<'E2'
#!/bin/sh
echo "$1 $(cat "$2/app.db" "$2/app.db-wal" | tr '\n' ' ')" >>asked-to-read
echo changed >"$2/app.db"
[ ! -e refuses ]
E2
chmod +x reads
export CHOSEN_BUILD_READS=$PWD/reads
ln -sfn "$PWD/store/one-app" stage
touch refuses
before=$(copied)
choose "$(name one-app)" || failed "the old build does not start when the new one cannot read the data"
runs two-app "a build comes that cannot read the data"
[ "$(cat asked-to-read)" = "$CHOSEN_BUILD_STORE/one-app old log " ] || failed "the new build was not asked with the data"
grep -q "cannot read the data" out || failed "it does not say that the build cannot read the data"
[ "$(copied)" = "$before" ] || failed "a copy is kept although nothing changes"
[ "$(cat "$database")" = old ] || failed "the question changed the data"
rm refuses
choose "$(name one-app)"
runs one-app "a build does not come that can read the data"
[ -z "$(find . -maxdepth 1 -name 'copies.reads-*')" ] || failed "the copy for the question is left"
rm asked-to-read
choose "$(name one-app)"
[ ! -e asked-to-read ] || failed "it asks although the build stays"
unset CHOSEN_BUILD_READS
ln -sfn "$PWD/store/two-app" stage
choose "$(name two-app)"

mkdir -p system/etc/systemd/system
echo "$PWD/system" >start-up
echo "choose $(name two-app)" >system/etc/systemd/system/app.service
export CHOSEN_BUILD_START_UP=$PWD/start-up CHOSEN_BUILD_UNIT=app.service
ln -sfn "$PWD/store/one-app" stage
chosen-build keep "$roots" stage/bin/app
before=$(copied)
choose "$(name one-app)" || failed "the old build does not start while a release waits"
runs two-app "a build comes to the data before its release is accepted"
[ "$(copied)" = "$before" ] || failed "it copies the data although nothing changes"
echo "choose $(name one-app)" >system/etc/systemd/system/app.service
choose "$(name one-app)"
runs one-app "a build does not come once its release is accepted"
unset CHOSEN_BUILD_START_UP CHOSEN_BUILD_UNIT

for number in $(seq 11 24); do
  build "$number-app"
  ln -sfn "$PWD/store/$number-app" stage
  chosen-build keep "$roots" stage/bin/app
  choose "$(name "$number-app")"
  sleep 1.1
done
[ "$(copied)" = 10 ] || failed "$(copied) copies are kept"
[ "$(find "$roots" -name '????????????????????????????????????????????????????????????????' | wc -l)" = 10 ] || failed "too many builds are kept"
[ -e "$roots/$(name 24-app)" ] && [ ! -e "$roots/$(name 11-app)" ] || failed "the wrong builds are kept"
runs 24-app "the last one runs"
echo "every case is as it should be"
