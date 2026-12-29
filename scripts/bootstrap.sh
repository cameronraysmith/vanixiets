#!/usr/bin/env bash
# Installs Nix with flakes switched on, where there is no Nix yet:
#
#   bash scripts/bootstrap.sh
#
# With --dry-run it installs nothing. It has to run before anything else is
# there, under the bash of every system, which is 3.2 on a Mac.
#
# A project holds this file as a copy, and a change to the copy is lost.
set -euo pipefail

# The release of https://github.com/NixOS/nix-installer that is used, and the
# SHA-256 of its program for each platform. The release has the number of the
# Nix that it installs.
pins='
aarch64-darwin 2.35.4 42cb8b257ace0bce5a5ee0d5bc36af47a6887004c00e8801940112c6e37beca3
aarch64-linux 2.35.4 4f02039533e0912cb5e6f819a2abcac87d78e19b76e377c2ee98e5ec10402341
x86_64-linux 2.35.4 60f39200fc2690bcf4da7ba3f8b2e4dee0118f487bc9f41cd4e153d1a02dce77
'

# The revision of nixpkgs that direnv is taken from, and the hash of its files,
# without which Nix would take whatever GitHub sends for that revision.
nixpkgs='dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0?narHash=sha256-Xzd94Vb2UCVgPn2bCJ3LAsga%2BoRiIb8/d8sUdNqcZNY%3D'

nix_dir=/nix
systemd_dir=/run/systemd/system

usage() {
  cat <<'END'
usage: bash scripts/bootstrap.sh [options]

Installs Nix with flakes switched on, and then direnv if you want it. Where Nix
is installed already, it says whether flakes work and changes nothing.

  --dry-run            download the installer, check it, show the command that
                       would run, and install nothing
  --yes                ask nothing at all: install Nix, and of the two choices
                       below only what is named
  --trusted-users      let the accounts that may use sudo choose binary caches,
  --no-trusted-users   or do not; either way it is not asked
  --with-direnv        install direnv and add its line to the start file of your
  --no-direnv          shell, or do not; either way it is not asked
END
}

die() {
  printf 'bootstrap: %s\n' "$@" >&2
  exit 1
}

# An empty line is a yes, unless $2 says that the answer has to be typed.
ask() {
  local answer choices='[Y/n]'
  [ -z "${2:-}" ] || choices='[y/n]'
  while true; do
    printf '%s %s ' "$1" "$choices"
    if ! read -r answer; then
      echo
      [ -z "${2:-}" ] || die "There was no answer. Nothing was installed."
      return 1
    fi
    case "$answer" in
      '') [ -n "${2:-}" ] || return 0 ;;
      [Yy] | [Yy][Ee][Ss]) return 0 ;;
      [Nn] | [Nn][Oo]) return 1 ;;
    esac
  done
}

# Nix, also when this shell was started before it was installed.
find_nix() {
  local dir
  command -v nix >/dev/null 2>&1 && return
  for dir in "$nix_dir/var/nix/profiles/default/bin" "${HOME:-/nonexistent}/.nix-profile/bin"; do
    if [ -x "$dir/nix" ]; then
      PATH=$dir:$PATH
      new_terminal=1
      return
    fi
  done
  return 1
}

# Reading a flake needs flakes and a store that answers, so it tests both.
report() {
  local version
  version=$(nix --version) || die "$(command -v nix) does not run."
  mkdir "$work/flake"
  echo '{ outputs = _: { }; }' >"$work/flake/flake.nix"
  if ! nix flake metadata "path:$work/flake" >/dev/null 2>"$work/error"; then
    if ! grep -q experimental "$work/error"; then
      cat "$work/error" >&2
      die "$version is installed, and cannot read a flake."
    fi
    die "$version is installed, and flakes are switched off. To switch them on for your account:" \
      "" \
      "  mkdir -p ~/.config/nix" \
      "  echo 'extra-experimental-features = nix-command flakes' >> ~/.config/nix/nix.conf"
  fi
  echo "$version is installed, and flakes work."
}

# Sets start_file and line for the shell of this account, if it is one that is
# known here.
choose_start_file() {
  local shell=${SHELL:-} file
  shell=${shell##*/}
  # shellcheck disable=SC2016 # the shell that starts expands it
  line='command -v direnv >/dev/null && eval "$(direnv hook '$shell')"'
  start_file=''
  case "$shell" in
    zsh) start_file=${ZDOTDIR:-$HOME}/.zshrc ;;
    fish)
      start_file=${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish
      line='command -v direnv >/dev/null && direnv hook fish | source'
      ;;
    bash)
      start_file=$HOME/.bashrc
      if [ "$(uname -s)" = Darwin ]; then
        # A terminal on a Mac starts bash as a login shell, which reads the
        # first of these files and no other.
        for file in .bash_profile .bash_login .profile; do
          start_file=$HOME/$file
          [ ! -e "$start_file" ] || break
          start_file=$HOME/.bash_profile
        done
      fi
      ;;
  esac
}

# $1 is yes, no, or empty to ask.
offer_direnv() {
  local choice=$1 start_file line add
  PATH=${HOME:-/nonexistent}/.nix-profile/bin:$PATH
  if command -v direnv >/dev/null 2>&1; then
    [ "$choice" != yes ] || echo "direnv is installed already; the start file of your shell is left as it is."
    return
  fi
  if [ "$choice" = no ] || [ -z "${HOME:-}" ]; then
    return
  fi
  # With sudo the files in HOME would belong to root.
  if [ -n "${SUDO_USER:-}" ] && [ "$(id -u)" = 0 ]; then
    [ "$choice" != yes ] || die "Nix works. Install direnv without sudo: it is for your account alone."
    return
  fi
  choose_start_file
  if [ -z "$choice" ]; then
    cat <<END

direnv enters the development shell of a project when you go into its directory,
after you allowed it there once with: direnv allow
It would be installed with Nix, for your account alone.
END
    [ -z "$start_file" ] || printf 'This line would be added to %s:\n\n  %s\n\n' "$start_file" "$line"
    ask "Install direnv?" || return 0
  fi
  # An older Nix knows only the former name of the command.
  add=add
  nix profile add --help >/dev/null 2>&1 || add=install
  nix profile "$add" "github:NixOS/nixpkgs/$nixpkgs#direnv" || die "Nix works, but direnv could not be installed."
  if [ -z "$start_file" ]; then
    echo "direnv is installed. Add it to your shell: https://direnv.net/docs/hook.html"
  elif [ -L "$start_file" ] || { [ -e "$start_file" ] && [ ! -w "$start_file" ]; }; then
    printf 'direnv is installed. %s is kept by something else, so add this line there yourself:\n\n  %s\n\n' "$start_file" "$line"
  elif grep -qs 'direnv hook' "$start_file"; then
    echo "direnv is installed. $start_file names it already."
  else
    mkdir -p "${start_file%/*}"
    printf '\n%s\n' "$line" >>"$start_file"
    echo "direnv is installed, and $start_file has its line."
  fi
  new_terminal=1
}

finish() {
  [ -z "$new_terminal" ] || echo "Open a new terminal in this directory, and go on with the README."
}

# Sets platform, version and sha256.
choose_installer() {
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) platform=aarch64-darwin ;;
    Linux-aarch64) platform=aarch64-linux ;;
    Linux-x86_64) platform=x86_64-linux ;;
    *) die "There is no installer for $(uname -s) on $(uname -m), only for Linux on x86_64 and aarch64 and for Macs with Apple silicon." ;;
  esac
  read -r version sha256 <<END
$(printf '%s\n' "$pins" | sed -n "s/^$platform //p")
END
}

# Sets installer. The directory is one that only this account can write, so
# that what is checked is also what runs.
download() {
  local url=https://github.com/NixOS/nix-installer/releases/download/$version/nix-installer-$platform sum
  command -v curl >/dev/null 2>&1 || die "This needs curl. Install it and run this again."
  echo "Downloading $url"
  installer=$work/nix-installer
  curl --proto '=https' --tlsv1.2 -sSfL --retry 3 --retry-delay 5 "$url" -o "$installer" ||
    die "The download failed. Nothing was installed."
  if command -v sha256sum >/dev/null 2>&1; then
    sum=$(sha256sum "$installer")
  else
    sum=$(shasum -a 256 "$installer")
  fi
  [ "${sum%% *}" = "$sha256" ] ||
    die "The downloaded file is not the one expected, so it was not run." \
      "  expected SHA-256 $sha256" \
      "  downloaded       ${sum%% *}"
  chmod +x "$installer"
  echo "Its SHA-256 is the one written in this script."
}

explain() {
  cat <<END

The installer of the NixOS project installs Nix $version for all accounts of
this machine. It needs root for that and calls sudo itself, which may ask for
your password. As root it

  - creates /nix, $place,
  - adds accounts that builds run under,
  - $service,
  - writes /etc/nix, and adds lines to the files in /etc from which bash, zsh
    and fish start, so that they find nix.
END
  if [ -n "$trusted" ]; then
    printf '\n/etc/nix/nix.conf will say: %s\n' "$trusted"
  fi
  cat <<END

To undo all of it later: /nix/nix-installer uninstall

END
}

main() {
  local dry='' yes='' trust='' direnv='' left='' word
  local platform version sha256 installer trusted=''
  local place='a directory' service='starts the service of Nix, and again at each boot'
  local command groups
  new_terminal=''
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1 ;;
      --yes) yes=1 ;;
      --trusted-users) trust=yes ;;
      --no-trusted-users) trust=no ;;
      --with-direnv) direnv=yes ;;
      --no-direnv) direnv=no ;;
      -h | --help)
        usage
        exit
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
    shift
  done

  work=${TMPDIR:-/tmp}
  work=$(mktemp -d "${work%/}/nix-bootstrap.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if [ -n "$dry" ]; then
    echo "Dry run: nothing will be installed."
  elif find_nix; then
    report
    offer_direnv "${direnv:-no}"
    finish
    exit
  elif [ -e "$nix_dir/receipt.json" ]; then
    die "An earlier installation did not finish, or lost its nix. Remove it and run this again:" \
      "" \
      "  $nix_dir/nix-installer uninstall"
  else
    left=$(ls -A "$nix_dir" 2>/dev/null || true)
    [ -z "$left" ] ||
      die "$nix_dir is not empty, and there is no nix in it that runs. This script leaves it as it is. Look at what it holds, move it away and run this again."
  fi

  choose_installer
  command=(install)
  if [ "${platform#*-}" = linux ] && [ ! -d "$systemd_dir" ]; then
    # Without systemd nothing starts the service, and only root can use Nix.
    [ -n "$dry" ] || [ "$(id -u)" = 0 ] ||
      die "systemd does not run here, so Nix could be installed for root alone." \
        "In a container, run this as root. Under WSL, switch systemd on first: https://learn.microsoft.com/windows/wsl/systemd"
    command=(install linux --init none)
    service='starts no service, so that only root can use Nix'
  fi
  command+=(--enable-flakes)
  # The group that may use sudo: admin on a Mac, wheel on Fedora and Arch, sudo
  # on Debian and Ubuntu. Nix passes over a group that does not exist. A machine
  # in a cloud often permits sudo to its one account and puts it in no group.
  groups='@wheel @sudo'
  if [ "${platform#*-}" = darwin ]; then
    groups=@admin
    place='a disk volume of its own, which FileVault does not protect'
  fi
  case " $(id -un) $(id -Gn) " in
    ' root '* | *' admin '* | *' wheel '* | *' sudo '*) ;;
    *) groups="$groups $(id -un)" ;;
  esac
  [ -n "$dry" ] || [ -n "$yes" ] || [ -t 0 ] ||
    die "There is no terminal to ask in. To install without being asked, use --yes."
  if [ -z "$trust$dry$yes" ]; then
    cat <<END
A project can name binary caches, from which Nix takes what is built already.
Nix uses them only for accounts that it trusts.
  Yes: the accounts that may use sudo are trusted ($groups). Any program that
       one of them runs can then become root through Nix, without a password.
  No:  only root is. Nix builds here whatever cache.nixos.org does not have,
       which can take from minutes to hours.
END
    ! ask "Trust the accounts that may use sudo?" typed || trust=yes
    echo
  fi
  if [ "$trust" = yes ]; then
    trusted="trusted-users = root $groups"
    command+=(--extra-conf "$trusted")
  fi
  [ -z "$yes" ] || command+=(--no-confirm)

  download
  explain
  if [ -n "$dry" ]; then
    echo "Without --dry-run, this would run now:"
    printf '  nix-installer'
    for word in "${command[@]}"; do
      case "$word" in *' '*) word="'$word'" ;; esac
      printf ' %s' "$word"
    done
    printf '\n'
    [ -n "$yes" ] || echo "It would ask before it installs Nix, and about trusted accounts and direnv unless an option says."
    exit
  fi
  [ -n "$yes" ] || echo "It now lists its steps and asks before it takes the first."
  "$installer" "${command[@]}" || die "The installer failed. Its message is above."
  # It also ends well when the answer to its question was no.
  find_nix || die "Nix was not installed."
  report
  if [ -n "$yes" ]; then
    direnv=${direnv:-no}
  fi
  offer_direnv "$direnv"
  finish
}

main "$@"
