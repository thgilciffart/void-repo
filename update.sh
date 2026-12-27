#!/bin/sh
set -e
cd "$(dirname "$0")"

newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$2" ]; }
ask() { curl -sS ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "https://api.github.com/repos/$1"; }
latest_tag() {
	new=$(ask "$1/releases/latest" | sed -n 's/^ *"tag_name": *"v\([^"]*\)".*/\1/p')
	[ -n "$new" ] || new=$(ask "$1/tags?per_page=50" | sed -n 's/^ *"name": *"v\([0-9.]*\)".*/\1/p' | sort -V | tail -1)
	case $new in ''|*[!0-9.]*) echo "$1: no version in \"$new\"" >&2; return 1;; esac
	printf '%s\n' "$new"
}
hash_tag() {
	curl -fsSL -o /tmp/source.tar.gz "https://github.com/$1/archive/refs/tags/v$2.tar.gz"
	sha256sum /tmp/source.tar.gz | cut -d' ' -f1
	rm -f /tmp/source.tar.gz
}

look() {
	t=srcpkgs/$1/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(latest_tag "$2")
	if ! newer "$now" "$new"; then echo "$1: $now is the newest"; return; fi
	sum=$(hash_tag "$2" "$new")
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "$1: $now -> $new"; changed=1
}

look_proton_api_core() {
	t=srcpkgs/python3-proton-vpn-api-core/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(latest_tag ProtonVPN/python-proton-vpn-api-core)
	if ! newer "$now" "$new"; then echo "python3-proton-vpn-api-core: $now is the newest"; return; fi
	pver=$(curl -fsSL "https://raw.githubusercontent.com/ProtonVPN/python-proton-vpn-api-core/v$new/Cargo.lock" \
		| awk '/^name = "protun"$/{f=1;next} f && /^version = /{gsub(/"/,"",$3); print $3; exit}')
	case $pver in ''|*[!0-9.]*) echo "python3-proton-vpn-api-core: no protun version in Cargo.lock" >&2; return 1;; esac
	sum1=$(hash_tag ProtonVPN/python-proton-vpn-api-core "$new")
	sum2=$(hash_tag ProtonVPN/protun "$pver")
	awk -v v="$new" -v pv="$pver" -v s1="$sum1" -v s2="$sum2" '
		/^version=/ { print "version=" v; next }
		/^revision=/ { print "revision=1"; next }
		/^_protun_version=/ { print "_protun_version=" pv; next }
		/^checksum="/ { print "checksum=\"" s1; skip=1; next }
		skip { print " " s2 "\""; skip=0; next }
		{ print }
	' "$t" > "$t.tmp" && mv "$t.tmp" "$t"
	echo "python3-proton-vpn-api-core: $now -> $new (protun $pver)"; changed=1
}

changed=
look netbird netbirdio/netbird
look genoma AkusenArcade/Genoma
look python3-proton-core ProtonVPN/python-proton-core
look python3-proton-keyring-linux ProtonVPN/python-proton-keyring-linux
look_proton_api_core
look proton-vpn-daemon ProtonVPN/proton-vpn-daemon
look proton-vpn-cli ProtonVPN/proton-vpn-cli
look proton-vpn-gtk-app ProtonVPN/proton-vpn-gtk-app
[ -z "$changed" ] || git ls-remote https://github.com/void-linux/void-packages HEAD | cut -f1 > void-packages
