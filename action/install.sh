#!/bin/sh
# Installs loopcraft from its GitHub releases (DIST-02, docs/install.md):
#
#   curl -fsSL https://github.com/ya-nsh/loopcraft-releases/releases/latest/download/install.sh | sh
#   curl -fsSL https://github.com/ya-nsh/loopcraft-releases/releases/latest/download/install.sh | sh -s -- --version 0.2.0 --dir ~/bin
#
# It finds the latest release (or the one asked for), downloads the archive
# for this OS and architecture and the release's checksums.txt, checks the
# archive's SHA-256 against it, and puts the binary in ~/.local/bin. It
# never asks for sudo: a directory you cannot write is an error that says
# to choose another with --dir (or to run it with sudo yourself).
#
# Options (each also an environment variable):
#   --version <v>  LOOPCRAFT_VERSION      release to install (default: the latest)
#   --dir <dir>    LOOPCRAFT_INSTALL_DIR  where to put the binary (default: ~/.local/bin)
#   --os <os>      LOOPCRAFT_OS           linux, darwin or windows (default: this one)
#   --arch <arch>  LOOPCRAFT_ARCH         amd64 or arm64 (default: this one)
#
# LOOPCRAFT_RELEASES_URL replaces https://github.com/ya-nsh/loopcraft-releases/releases,
# for a mirror (and the tests, which serve a fake release).
#
# LOOPCRAFT_CHECKSUMS names a checksums.txt already downloaded, and
# checked, to use instead of downloading the release's: the GitHub Action
# verifies the release's signature over checksums.txt first, and passes
# that same file, so the archive is checked against the signed sums and
# not against a second download that could differ.
#
# The whole script is inside main, called on the last line, so a download
# cut short by the network runs nothing at all.

set -eu

main() {
	releases=${LOOPCRAFT_RELEASES_URL:-https://github.com/ya-nsh/loopcraft-releases/releases}
	releases=${releases%/}
	version=${LOOPCRAFT_VERSION:-}
	dir=${LOOPCRAFT_INSTALL_DIR:-}
	os=${LOOPCRAFT_OS:-}
	arch=${LOOPCRAFT_ARCH:-}

	while [ $# -gt 0 ]; do
		case $1 in
		--version | -v)
			need_value "$@"
			version=$2
			shift 2
			;;
		--version=*)
			version=${1#*=}
			shift
			;;
		--dir | -d)
			need_value "$@"
			dir=$2
			shift 2
			;;
		--dir=*)
			dir=${1#*=}
			shift
			;;
		--os)
			need_value "$@"
			os=$2
			shift 2
			;;
		--os=*)
			os=${1#*=}
			shift
			;;
		--arch)
			need_value "$@"
			arch=$2
			shift 2
			;;
		--arch=*)
			arch=${1#*=}
			shift
			;;
		--help | -h)
			usage
			exit 0
			;;
		*) die "unknown option $1 (try --help)" ;;
		esac
	done

	if [ -z "$dir" ]; then
		[ -n "${HOME:-}" ] || die "HOME is not set; choose a directory with --dir"
		dir=$HOME/.local/bin
	fi
	[ -n "$os" ] || os=$(detect_os)
	[ -n "$arch" ] || arch=$(detect_arch "$os")
	case $os in
	linux | darwin | windows) ;;
	*) die "no release for OS \"$os\" (linux, darwin and windows are built)" ;;
	esac
	case $arch in
	amd64 | arm64) ;;
	*) die "no release for architecture \"$arch\" (amd64 and arm64 are built)" ;;
	esac

	downloader=$(find_downloader)
	# An https source must not be redirected down to plain http; a
	# plain-http mirror (or the tests' server) may stay plain http.
	case $releases in
	https://*) proto="=https" ;;
	*) proto="=http,https" ;;
	esac

	if [ -z "$version" ] || [ "$version" = latest ]; then
		version=$(latest_version)
	fi
	version=${version#v}
	case $version in
	"" | *[!0-9A-Za-z.+-]*) die "\"$version\" is not a version" ;;
	esac
	tag=v$version

	ext=tar.gz
	exe=loopcraft
	if [ "$os" = windows ]; then
		ext=zip
		exe=loopcraft.exe
	fi
	# The name goreleaser gives the archive (.goreleaser.yaml); package
	# internal/release has the same rule, and its tests compare the two.
	archive=loopcraft_${version}_${os}_${arch}.${ext}

	tmp=$(mktemp -d 2>/dev/null || mktemp -d -t loopcraft)
	trap 'rm -rf "$tmp"' EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM

	say "downloading loopcraft $version for $os/$arch"
	fetch "$releases/download/$tag/$archive" "$tmp/$archive" ||
		die "could not download $archive from $releases/download/$tag (is $version a release with a $os/$arch build?)"
	if [ -n "${LOOPCRAFT_CHECKSUMS:-}" ]; then
		[ -f "$LOOPCRAFT_CHECKSUMS" ] || die "LOOPCRAFT_CHECKSUMS names $LOOPCRAFT_CHECKSUMS, which is not a file"
		cp "$LOOPCRAFT_CHECKSUMS" "$tmp/checksums.txt"
	else
		fetch "$releases/download/$tag/checksums.txt" "$tmp/checksums.txt" ||
			die "could not download checksums.txt for $tag"
	fi

	want=$(awk -v f="$archive" '$2 == f || $2 == "*" f { print $1; exit }' "$tmp/checksums.txt")
	[ -n "$want" ] || die "checksums.txt for $tag has no line for $archive"
	got=$(sha256 "$tmp/$archive")
	if [ "$got" != "$want" ]; then
		die "checksum mismatch for $archive: got $got, checksums.txt says $want; nothing was installed"
	fi

	mkdir -p "$tmp/x"
	case $ext in
	tar.gz) tar -xzf "$tmp/$archive" -C "$tmp/x" ;;
	zip)
		command -v unzip >/dev/null 2>&1 || die "unzip is needed to unpack $archive"
		unzip -q "$tmp/$archive" -d "$tmp/x"
		;;
	esac
	[ -f "$tmp/x/$exe" ] || die "$archive has no $exe in it"

	mkdir -p "$dir" 2>/dev/null || die "cannot create $dir; choose another directory with --dir"
	[ -w "$dir" ] || die "cannot write to $dir; choose another directory with --dir, or run this script with sudo yourself"
	# Copy next to the target, then rename over it: a rename within one
	# directory is atomic, so a running loopcraft keeps its old file and
	# nothing ever sees half a binary.
	new=$dir/.$exe.new.$$
	cp "$tmp/x/$exe" "$new"
	chmod 0755 "$new"
	mv -f "$new" "$dir/$exe" || {
		rm -f "$new"
		die "could not replace $dir/$exe"
	}

	say "installed loopcraft $version to $dir/$exe"
	case ":${PATH:-}:" in
	*":$dir:"* | *":${dir%/}:"*) ;;
	*) say "$dir is not on your PATH; add it, e.g. in ~/.profile: export PATH=\"$dir:\$PATH\"" ;;
	esac
}

usage() {
	cat <<'EOF'
Install loopcraft from its GitHub releases.

Usage: install.sh [--version <v>] [--dir <dir>] [--os <os>] [--arch <arch>]

  --version <v>  release to install, e.g. 0.2.0 (default: the latest)
  --dir <dir>    where to put the binary (default: ~/.local/bin)
  --os <os>      linux, darwin or windows (default: this machine's)
  --arch <arch>  amd64 or arm64 (default: this machine's)
EOF
}

say() { printf 'loopcraft-install: %s\n' "$*" >&2; }
die() {
	say "error: $*"
	exit 1
}

need_value() {
	[ $# -ge 2 ] || die "$1 needs a value"
}

detect_os() {
	case $(uname -s) in
	Linux) echo linux ;;
	Darwin) echo darwin ;;
	MINGW* | MSYS* | CYGWIN* | Windows_NT) echo windows ;;
	*) uname -s | tr '[:upper:]' '[:lower:]' ;;
	esac
}

detect_arch() {
	m=$(uname -m)
	case $m in
	x86_64 | amd64) m=amd64 ;;
	aarch64 | arm64 | armv8*) m=arm64 ;;
	esac
	# A shell under Rosetta 2 reports x86_64 on Apple silicon; the native
	# build is the one to install.
	if [ "$1" = darwin ] && [ "$m" = amd64 ] &&
		[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 1 ]; then
		m=arm64
	fi
	echo "$m"
}

find_downloader() {
	if command -v curl >/dev/null 2>&1; then
		echo curl
	elif command -v wget >/dev/null 2>&1; then
		# BusyBox's wget (Alpine, many containers) has no --https-only, so
		# it cannot refuse a redirect from https down to plain http, which
		# the checksum would not catch: it comes from the same place.
		if wget --help 2>&1 | grep -q BusyBox; then
			die "BusyBox wget cannot be told to stay on https; install curl (apk add curl) or GNU wget"
		fi
		echo wget
	else
		die "curl or wget is needed to download loopcraft"
	fi
}

# fetch URL FILE downloads URL to FILE, failing on any HTTP error.
fetch() {
	case $downloader in
	curl) curl --proto "$proto" -fsSL --retry 3 -o "$2" "$1" ;;
	wget)
		if [ "$proto" = "=https" ]; then
			wget --https-only -q -O "$2" "$1"
		else
			wget -q -O "$2" "$1"
		fi
		;;
	esac
}

# latest_version prints the latest release's tag. GitHub redirects
# <releases>/latest to <releases>/tag/<tag>, which needs no API call (and
# so meets no API rate limit).
latest_version() {
	case $downloader in
	curl)
		url=$(curl --proto "$proto" -fsSLI -o /dev/null -w '%{url_effective}' "$releases/latest") ||
			die "could not find the latest release at $releases/latest; is anything released yet? Choose one with --version"
		;;
	wget)
		# wget prints each response's headers; the last Location is
		# where the redirects ended.
		url=$(wget -S --spider "$releases/latest" 2>&1 | awk 'tolower($1) == "location:" { l = $2 } END { print l }' | tr -d '\r')
		;;
	esac
	case $url in
	*/tag/v*) echo "${url##*/tag/}" ;;
	*) die "could not find the latest release at $releases/latest (got \"$url\"); is anything released yet? Choose one with --version" ;;
	esac
}

sha256() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{ print $1 }'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{ print $1 }'
	elif command -v openssl >/dev/null 2>&1; then
		openssl dgst -sha256 -r "$1" | awk '{ print $1 }'
	else
		die "sha256sum, shasum or openssl is needed to check the download"
	fi
}

main "$@"
