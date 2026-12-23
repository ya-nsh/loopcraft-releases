#!/usr/bin/env bash
# Installs the loopcraft release the GitHub Action runs: action.yml's
# "Install loopcraft" step. Published with the Action from loopcraft's
# source repository (DIST-06, .github/releases-repo/action/setup.sh there),
# so an edit made in the public repository is overwritten.
#
# Everything it executes comes with the Action, at the commit the workflow
# pinned: this script, install.sh beside it (the source repository's
# install.sh) and signing_keys.txt (the keys every loopcraft build trusts,
# internal/release/signing_keys.txt there). From the release it downloads
# only data, checked before use: checksums.txt, whose ed25519 signature
# (checksums.txt.sig) must verify with one of those keys before anything
# else is downloaded, then the archive, which install.sh checks against
# that same checksums.txt (LOOPCRAFT_CHECKSUMS), never a second download.
#
# The release is the version input (INPUT_VERSION), else the tag the
# workflow pinned the Action to (ACTION_REF, github.action_ref; when that
# is empty, as it can be in a composite action's steps, the ref is read
# from the Action's path, _actions/<owner>/<repo>/<ref>, slashes kept),
# else the latest, with a notice. A ref that is not a version tag
# (@main, @release/v1.2.0, a commit) also means the latest. A release
# older than min_version, explicit or latest, is refused before anything
# is installed: it has no "loopcraft github-action" and would read the
# command as a prompt.
#
# LOOPCRAFT_RELEASES_URL replaces the releases' URL, for a mirror and the
# tests; the signature is checked against the shipped keys either way.
set -euo pipefail

# min_version is the first release with "loopcraft github-action", the
# program the Action runs. internal/ghaction's TestActionMinVersion keeps
# it in step with CHANGELOG.md.
min_version=0.1.2

releases=${LOOPCRAFT_RELEASES_URL:-https://github.com/ya-nsh/loopcraft-releases/releases}
releases=${releases%/}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
semver='^v?([0-9]+)\.([0-9]+)\.([0-9]+)(-[0-9A-Za-z.-]+)?$'
# An https source must not be redirected down to plain http; a plain-http
# mirror (the tests' server) may stay plain http. install.sh does the same.
case $releases in
https://*) proto='=https' ;;
*) proto='=http,https' ;;
esac

# fail ends the step with an error annotation. The functions that can
# fail set variables rather than print what they find, so fail never runs
# in a command substitution, where its message would be captured and its
# exit end only the subshell.
fail() {
	echo "::error title=loopcraft::$*"
	exit 1
}

# ref_from_path prints the ref in an action's path,
# <runner>/_actions/<owner>/<repo>/<ref>, all of it (release/v1.2.0 stays
# whole), or nothing for a path of another shape (a local action).
ref_from_path() {
	local p=$1 rest
	case $p in
	*/_actions/*/*/*) ;;
	*) return 0 ;;
	esac
	rest=${p##*/_actions/}
	rest=${rest#*/}
	rest=${rest#*/}
	printf '%s\n' "$rest"
}

# latest sets version to the latest release's: GitHub redirects
# <releases>/latest to <releases>/tag/<tag>, with no API call.
latest() {
	local url
	url=$(curl --proto "$proto" -fsSLI --retry 3 -o /dev/null -w '%{url_effective}' "$releases/latest") ||
		fail "could not find the latest release at $releases/latest"
	case $url in
	*/tag/v*) version=${url##*/tag/v} ;;
	*) fail "could not find the latest release at $releases/latest (got \"$url\"); set the version input" ;;
	esac
}

# older a b succeeds when version a comes before version b in semantic
# version order (a pre-release before its release).
older() {
	local a b i
	[[ $1 =~ $semver ]]
	a=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}")
	[[ $2 =~ $semver ]]
	b=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}")
	for i in 0 1 2; do
		if ((10#${a[i]} != 10#${b[i]})); then
			((10#${a[i]} < 10#${b[i]}))
			return
		fi
	done
	[ -n "${a[3]}" ] && [ -z "${b[3]}" ]
}

# find_openssl sets openssl to an OpenSSL of version 3 or later, which verifies
# ed25519 signatures (pkeyutl -rawin): the one on PATH (Ubuntu runners),
# else Homebrew's (macOS runners, whose own openssl is LibreSSL).
find_openssl() {
	local o
	for o in openssl /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl; do
		if command -v "$o" >/dev/null 2>&1 && [[ $("$o" version 2>/dev/null) =~ ^OpenSSL\ ([3-9]|[1-9][0-9]) ]]; then
			openssl=$o
			return 0
		fi
	done
	fail "OpenSSL 3 or later is needed to verify the release's signature (Ubuntu runners have it; on macOS, brew install openssl@3)"
}

# verify sums sig keys succeeds when a signature in sig (one base64
# ed25519 signature per line, as loopcraft signs releases) verifies over
# sums with a key in keys (signing_keys.txt's format), with $openssl.
# Lines that are not a signature are passed over, as loopcraft update
# does. It only ever succeeds on a signature that verified.
verify() {
	local sums=$1 sig=$2 keys=$3 dir key line i n=0
	dir=$(mktemp -d)
	while read -r key _; do
		case $key in "" | "#"*) continue ;; esac
		# An ed25519 public key as DER: the SubjectPublicKeyInfo prefix
		# for the algorithm, then the 32 raw bytes.
		{
			printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'
			printf '%s' "$key" | "$openssl" base64 -d -A
		} >"$dir/key$n.der" 2>/dev/null || continue
		if (($(wc -c <"$dir/key$n.der") == 44)); then
			n=$((n + 1))
		fi
	done < <(cat "$keys"; echo)
	[ "$n" -gt 0 ] || fail "the Action trusts no release signing key ($keys), so it cannot verify a release"
	while IFS= read -r line || [ -n "$line" ]; do
		line=${line%$'\r'}
		[ -n "$line" ] || continue
		printf '%s' "$line" | "$openssl" base64 -d -A >"$dir/sig" 2>/dev/null || continue
		(($(wc -c <"$dir/sig") == 64)) || continue
		for ((i = 0; i < n; i++)); do
			if "$openssl" pkeyutl -verify -pubin -keyform DER -inkey "$dir/key$i.der" -rawin -in "$sums" -sigfile "$dir/sig" >/dev/null 2>&1; then
				rm -rf "$dir"
				return 0
			fi
		done
	done <"$sig"
	rm -rf "$dir"
	return 1
}

version=${INPUT_VERSION:-}
if [ -n "$version" ]; then
	[[ $version =~ $semver ]] || fail "version '$version' is not a release version such as 1.2.0"
else
	ref=${ACTION_REF:-}
	if [ -z "$ref" ]; then
		ref=$(ref_from_path "${GITHUB_ACTION_PATH:-$here/..}")
	fi
	if [[ $ref =~ $semver ]]; then
		version=$ref
	fi
fi
version=${version#v}
if [ -z "$version" ]; then
	echo "::notice title=loopcraft::this action is not pinned to a release (ref '${ref:-}'), so it runs the latest. Pin one (ya-nsh/loopcraft-releases@v$min_version or later) or set the version input."
	latest
	[[ $version =~ $semver ]] || fail "the latest release's tag, v$version, is not a release version"
	if older "$version" "$min_version"; then
		fail "the latest release, $version, cannot run this action, which needs loopcraft $min_version or later (it runs \"loopcraft github-action\"). No release that can is out yet; until one is, the action cannot run."
	fi
elif older "$version" "$min_version"; then
	fail "loopcraft $version cannot run this action, which needs $min_version or later (it runs \"loopcraft github-action\"); set the version input to a newer release, or leave it empty"
fi

find_openssl
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tag=v$version
for f in checksums.txt checksums.txt.sig; do
	curl --proto "$proto" -fsSL --retry 3 -o "$tmp/$f" "$releases/download/$tag/$f" ||
		fail "could not download $f of $tag from $releases (is $version a signed release?)"
done
verify "$tmp/checksums.txt" "$tmp/checksums.txt.sig" "$here/signing_keys.txt" ||
	fail "the signature over $tag's checksums.txt does not verify with a key the action trusts; nothing was installed"
echo "loopcraft: $tag's checksums.txt is signed by a trusted release key"

LOOPCRAFT_CHECKSUMS=$tmp/checksums.txt \
	LOOPCRAFT_RELEASES_URL=$releases \
	LOOPCRAFT_VERSION=$version \
	LOOPCRAFT_INSTALL_DIR=${RUNNER_TEMP:?}/loopcraft-bin \
	sh "$here/install.sh"
"$RUNNER_TEMP/loopcraft-bin/loopcraft" --version
