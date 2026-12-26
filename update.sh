#!/bin/sh
# Raises each template to its project's newest release, where that is newer.
set -e
cd "$(dirname "$0")"
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$2" ]; }
ask() { curl -sS ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "https://api.github.com/repos/$1"; }
look() { # look PACKAGE OWNER/REPO
	t=srcpkgs/$1/template
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "$2/releases/latest" | sed -n 's/^ *"tag_name": *"v\([^"]*\)".*/\1/p')
	# Some only tag theirs.
	[ -n "$new" ] || new=$(ask "$2/tags?per_page=50" | sed -n 's/^ *"name": *"v\([0-9.]*\)".*/\1/p' | sort -V | tail -1)
	# Only a plain version goes into the template.
	case $new in ''|*[!0-9.]*) echo "$1: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "$1: $now is the newest"; return; fi
	curl -fsSL -o /tmp/source.tar.gz "https://github.com/$2/archive/refs/tags/v$new.tar.gz"
	sum=$(sha256sum /tmp/source.tar.gz | cut -d' ' -f1); rm /tmp/source.tar.gz
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "$1: $now -> $new"; changed=1
}
changed=
look netbird netbirdio/netbird
look genoma AkusenArcade/Genoma
# Built against what Void has now.
[ -z "$changed" ] || git ls-remote https://github.com/void-linux/void-packages HEAD | cut -f1 > void-packages
