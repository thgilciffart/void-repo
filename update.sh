#!/bin/sh
set -e
cd "$(dirname "$0")"

newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$2" ]; }
valid_sha256() {
	case $1 in ''|*[!0-9a-f]*) return 1;; esac
	[ "${#1}" -eq 64 ]
}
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

look_ly() {
	t=srcpkgs/ly/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(git ls-remote --tags https://codeberg.org/fairyglade/ly.git \
		| sed -n 's|.*refs/tags/v\([0-9.]*\)$|\1|p' | sort -V | tail -1)
	case $new in ''|*[!0-9.]*) echo "ly: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "ly: $now is the newest"; return; fi
	curl -fsSL -o /tmp/source.tar.gz "https://codeberg.org/fairyglade/ly/archive/v$new.tar.gz"
	sum1=$(sha256sum /tmp/source.tar.gz | cut -d' ' -f1); rm -f /tmp/source.tar.gz
	curl -fsSL -o /tmp/vendor.tar.zst "https://codeberg.org/fairyglade/ly/releases/download/v$new/vendor.tar.zst"
	sum2=$(sha256sum /tmp/vendor.tar.zst | cut -d' ' -f1); rm -f /tmp/vendor.tar.zst
	zsum=$(awk '/^checksum="/{f=1;next} f{c++; if(c==2){gsub(/"/,"",$1); print $1; exit}}' "$t")
	awk -v v="$new" -v s1="$sum1" -v s2="$sum2" -v s3="$zsum" '
		/^version=/ { print "version=" v; next }
		/^revision=/ { print "revision=1"; next }
		/^checksum="/ { print "checksum=\"" s1; skip=2; next }
		skip == 2 { print " " s2; skip=1; next }
		skip == 1 { print " " s3 "\""; skip=0; next }
		{ print }
	' "$t" > "$t.tmp" && mv "$t.tmp" "$t"
	echo "ly: $now -> $new"; changed=1
}

look_helium_loft() {
	t=srcpkgs/helium-loft/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	tag=$(ask "chefpenguino/helium-loft/releases?per_page=10" \
		| sed -n 's/^ *"tag_name": *"\([0-9][0-9.]*-[0-9]*\)".*/\1/p' | head -1)
	case $tag in [0-9]*-[0-9]*) ;; *) echo "helium-loft: no tag in \"$tag\"" >&2; return 1;; esac
	base=${tag%-*}
	rel=${tag##*-}
	new="${base}.${rel}"
	if ! newer "$now" "$new"; then
		echo "helium-loft: $now is the newest"; return
	fi
	curl -fsSL -o /tmp/helium.tar.xz \
		"https://github.com/chefpenguino/helium-loft/releases/download/${tag}/helium-loft-${base}-x86_64_linux.tar.xz"
	sum=$(sha256sum /tmp/helium.tar.xz | cut -d' ' -f1); rm -f /tmp/helium.tar.xz
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^_ver=.*/_ver=$base/; s/^_tag=.*/_tag=$tag/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "helium-loft: $now -> $new"; changed=1
}

look_bitwarden() {
	t=srcpkgs/bitwarden/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "bitwarden/clients/releases?per_page=20" \
		| sed -n 's/^ *"tag_name": *"desktop-v\([0-9.]*\)".*/\1/p' | sort -V | tail -1)
	case $new in ''|*[!0-9.]*) echo "bitwarden: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "bitwarden: $now is the newest"; return; fi
	curl -fsSL -o /tmp/bw.deb \
		"https://github.com/bitwarden/clients/releases/download/desktop-v${new}/oss-Bitwarden-${new}-amd64.deb"
	sum=$(sha256sum /tmp/bw.deb | cut -d' ' -f1); rm -f /tmp/bw.deb
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "bitwarden: $now -> $new"; changed=1
}

look_maple_mono() {
	t=srcpkgs/font-maple-mono/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(latest_tag subframe7536/maple-font)
	if ! newer "$now" "$new"; then echo "font-maple-mono: $now is the newest"; return; fi
	curl -fsSL -o /tmp/maple-ttf.zip "https://github.com/subframe7536/maple-font/releases/download/v${new}/MapleMono-TTF.zip"
	sum1=$(sha256sum /tmp/maple-ttf.zip | cut -d' ' -f1); rm -f /tmp/maple-ttf.zip
	curl -fsSL -o /tmp/maple-nf.zip "https://github.com/subframe7536/maple-font/releases/download/v${new}/MapleMono-NF.zip"
	sum2=$(sha256sum /tmp/maple-nf.zip | cut -d' ' -f1); rm -f /tmp/maple-nf.zip
	awk -v v="$new" -v s1="$sum1" -v s2="$sum2" '
		/^version=/ { print "version=" v; next }
		/^revision=/ { print "revision=1"; next }
		/^checksum="/ { print "checksum=\"" s1; skip=1; next }
		skip { print " " s2 "\""; skip=0; next }
		{ print }
	' "$t" > "$t.tmp" && mv "$t.tmp" "$t"
	echo "font-maple-mono: $now -> $new"; changed=1
}

look_stix_two() {
	t=srcpkgs/font-stix-two/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "stipub/stixfonts/releases/latest" \
		| sed -n 's/^ *"tag_name": *"v\([0-9][0-9a-zA-Z.]*\)".*/\1/p' | head -1)
	case $new in ''|*[!0-9a-zA-Z.]*) echo "font-stix-two: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "font-stix-two: $now is the newest"; return; fi
	curl -fsSL -o /tmp/stix-two.tar.gz \
		"https://github.com/stipub/stixfonts/archive/refs/tags/v${new}.tar.gz" \
		|| { rm -f /tmp/stix-two.tar.gz; return 1; }
	sum=$(sha256sum /tmp/stix-two.tar.gz | cut -d' ' -f1); rm -f /tmp/stix-two.tar.gz
	valid_sha256 "$sum" || { echo "font-stix-two: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "font-stix-two: $now -> $new"; changed=1
}

look_paper_mono() {
	t=srcpkgs/font-paper-mono/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(latest_tag paper-design/paper-mono)
	if ! newer "$now" "$new"; then echo "font-paper-mono: $now is the newest"; return; fi
	curl -fsSL -o /tmp/paper-mono.zip \
		"https://github.com/paper-design/paper-mono/releases/download/v${new}/paper-mono-v${new}.zip" \
		|| { rm -f /tmp/paper-mono.zip; return 1; }
	sum=$(sha256sum /tmp/paper-mono.zip | cut -d' ' -f1); rm -f /tmp/paper-mono.zip
	valid_sha256 "$sum" || { echo "font-paper-mono: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "font-paper-mono: $now -> $new"; changed=1
}

look_t3_code() {
	t=srcpkgs/t3-code/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "pingdotgg/t3code/releases/latest" | sed -n 's/^ *"tag_name": *"v\([0-9.]*\)".*/\1/p')
	case $new in ''|*[!0-9.]*) echo "t3-code: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "t3-code: $now is the newest"; return; fi
	curl -fsSL -o /tmp/t3.deb \
		"https://github.com/pingdotgg/t3code/releases/download/v${new}/T3-Code-${new}-amd64.deb"
	sum=$(sha256sum /tmp/t3.deb | cut -d' ' -f1); rm -f /tmp/t3.deb
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "t3-code: $now -> $new"; changed=1
}

look_t3_code_nightly() {
	t=srcpkgs/t3-code-nightly/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	raw=$(ask "pingdotgg/t3code/releases?per_page=20" \
		| sed -n 's/^ *"tag_name": *"v\([0-9.]*-nightly\.[0-9.]*\)".*/\1/p' | head -1)
	case $raw in [0-9]*-nightly.[0-9]*) ;; *) echo "t3-code-nightly: no nightly tag in \"$raw\"" >&2; return 1;; esac
	new=$(printf '%s' "$raw" | sed 's/-nightly\././')
	if ! newer "$now" "$new"; then echo "t3-code-nightly: $now is the newest"; return; fi
	curl -fsSL -o /tmp/t3-nightly.deb \
		"https://github.com/pingdotgg/t3code/releases/download/v${raw}/T3-Code-${raw}-amd64.deb"
	sum=$(sha256sum /tmp/t3-nightly.deb | cut -d' ' -f1); rm -f /tmp/t3-nightly.deb
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^_ver=.*/_ver=\"$raw\"/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "t3-code-nightly: $now -> $new"; changed=1
}

look_cider() {
	t=srcpkgs/cider/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	idx=$(curl -fsSL "https://repo.cider.sh/apt/dists/stable/main/binary-amd64/Packages")
	stanza=$(printf '%s\n' "$idx" | awk 'BEGIN{RS=""} /^Package: cider(\n|$)/ {print; exit}')
	new=$(printf '%s\n' "$stanza" | sed -n 's/^Version: *//p' | head -1)
	deb=$(printf '%s\n' "$stanza" | sed -n 's/^Filename: *//p' | head -1)
	sum=$(printf '%s\n' "$stanza" | sed -n 's/^SHA256: *//p' | head -1)
	case $new in ''|*[!0-9.]*) echo "cider: no version in \"$new\"" >&2; return 1;; esac
	[ -n "$deb" ] && [ -n "$sum" ] || { echo "cider: missing Filename/SHA256" >&2; return 1; }
	if ! newer "$now" "$new"; then echo "cider: $now is the newest"; return; fi
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s|^_deb=.*|_deb=\"$deb\"|; s/^checksum=.*/checksum=$sum/" "$t"
	echo "cider: $now -> $new"; changed=1
}

look_helium() {
	t=srcpkgs/helium/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "imputnet/helium-linux/releases/latest" \
		| sed -n 's/^ *"tag_name": *"\([0-9][0-9.]*\)".*/\1/p' | head -1)
	case $new in ''|*[!0-9.]*) echo "helium: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "helium: $now is the newest"; return; fi
	curl -fsSL -o /tmp/helium-linux.tar.xz \
		"https://github.com/imputnet/helium-linux/releases/download/${new}/helium-${new}-x86_64_linux.tar.xz" \
		|| { rm -f /tmp/helium-linux.tar.xz; return 1; }
	sum=$(sha256sum /tmp/helium-linux.tar.xz | cut -d' ' -f1); rm -f /tmp/helium-linux.tar.xz
	valid_sha256 "$sum" || { echo "helium: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "helium: $now -> $new"; changed=1
}

look_vesktop() {
	t=srcpkgs/vesktop/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "Vencord/Vesktop/releases/latest" \
		| sed -n 's/^ *"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -1)
	case $new in ''|*[!0-9.]*) echo "vesktop: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "vesktop: $now is the newest"; return; fi
	curl -fsSL -o /tmp/vesktop.deb \
		"https://github.com/Vencord/Vesktop/releases/download/v${new}/vesktop_${new}_amd64.deb" \
		|| { rm -f /tmp/vesktop.deb; return 1; }
	sum=$(sha256sum /tmp/vesktop.deb | cut -d' ' -f1); rm -f /tmp/vesktop.deb
	valid_sha256 "$sum" || { echo "vesktop: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "vesktop: $now -> $new"; changed=1
}

look_discord_app() {
	pkg=$1; ch=$2
	t=srcpkgs/$pkg/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	url=$(curl -fsSI -o /dev/null -w '%{url_effective}' -L \
		"https://discord.com/api/downloads/distributions/app/installers/latest?arch=x64&channel=${ch}&platform=linux&format=deb") || return 1
	new=$(printf '%s\n' "$url" | sed -n 's|.*/linux/x64/\([0-9][0-9.]*\)/[^/?]*\.deb.*|\1|p')
	case $new in ''|*[!0-9.]*) echo "$pkg: no version in \"$url\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "$pkg: $now is the newest"; return; fi
	curl -fsSL -o "/tmp/$pkg.deb" "$url" || { rm -f "/tmp/$pkg.deb"; return 1; }
	sum=$(sha256sum "/tmp/$pkg.deb" | cut -d' ' -f1); rm -f "/tmp/$pkg.deb"
	valid_sha256 "$sum" || { echo "$pkg: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "$pkg: $now -> $new"; changed=1
}

look_discord() { look_discord_app discord stable; }
look_discord_ptb() { look_discord_app discord-ptb ptb; }
look_discord_canary() { look_discord_app discord-canary canary; }

look_discord_phoenix_ch() {
	pkg=$1; ch=$2
	t=srcpkgs/$pkg/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	json=$(curl -fsSL "https://discord.com/api/updates/distributions/phoenix/manifests/latest?channel=${ch}&platform=linux&arch=x64") || return 1
	info=$(printf '%s' "$json" | python3 -c '
import json, sys
full = json.load(sys.stdin)["full"]
ver = ".".join(str(x) for x in full["host_version"])
sha = full["package_sha256"].lower()
print(ver, sha)
') || return 1
	new=${info%% *}
	sum=${info#* }
	[ -n "$new" ] && [ -n "$sum" ] && [ "$new" != "$info" ] || { echo "$pkg: missing version/sha256 in manifest" >&2; return 1; }
	case $new in ''|*[!0-9.]*) echo "$pkg: no version in \"$new\"" >&2; return 1;; esac
	valid_sha256 "$sum" || { echo "$pkg: invalid sha256 \"$sum\"" >&2; return 1; }
	if ! newer "$now" "$new"; then echo "$pkg: $now is the newest"; return; fi
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "$pkg: $now -> $new"; changed=1
}

look_discord_phoenix() { look_discord_phoenix_ch discord-phoenix stable; }
look_discord_phoenix_ptb() { look_discord_phoenix_ch discord-phoenix-ptb ptb; }
look_discord_phoenix_canary() { look_discord_phoenix_ch discord-phoenix-canary canary; }

look_ladybird() {
	t=srcpkgs/ladybird/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	json=$(curl -fsSL "https://download.ladybird.org/releases.json") || return 1
	info=$(printf '%s' "$json" | python3 -c '
import json, sys
rel = json.load(sys.stdin)["releases"][0]
ver = rel["version"]
for dl in rel.get("downloads", []):
    if dl.get("platform") == "Linux" and dl.get("architecture") == "x86_64" and dl.get("name", "").endswith(".AppImage"):
        print(ver, dl["sha256"].lower())
        sys.exit(0)
') || return 1
	new=${info%% *}
	sum=${info#* }
	[ -n "$new" ] && [ -n "$sum" ] && [ "$new" != "$info" ] || { echo "ladybird: no Linux x86_64 AppImage in releases.json" >&2; return 1; }
	case $new in ''|*[!0-9.]*) echo "ladybird: no version in \"$new\"" >&2; return 1;; esac
	valid_sha256 "$sum" || { echo "ladybird: invalid sha256 \"$sum\"" >&2; return 1; }
	if ! newer "$now" "$new"; then echo "ladybird: $now is the newest"; return; fi
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "ladybird: $now -> $new"; changed=1
}

look_elaris() {
	t=srcpkgs/elaris/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "obliqueco/elaris/releases/latest" \
		| sed -n 's/^ *"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -1)
	case $new in ''|*[!0-9.]*) echo "elaris: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "elaris: $now is the newest"; return; fi
	raw=$(curl -fsSL "https://github.com/obliqueco/elaris/releases/download/v${new}/Elaris-${new}-linux-x86_64.deb.sha256") || return 1
	sum=$(printf '%s\n' "$raw" | awk '{print tolower($1); exit}')
	valid_sha256 "$sum" || { echo "elaris: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "elaris: $now -> $new"; changed=1
}

look_brave_pkg() {
	pkg=$1; prefix=$2
	t=srcpkgs/$pkg/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(ask "brave/brave-browser/releases/latest" \
		| sed -n 's/^ *"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -1)
	case $new in ''|*[!0-9.]*) echo "$pkg: no version in \"$new\"" >&2; return 1;; esac
	if ! newer "$now" "$new"; then echo "$pkg: $now is the newest"; return; fi
	raw=$(curl -fsSL "https://github.com/brave/brave-browser/releases/download/v${new}/${prefix}_${new}_amd64.deb.sha256") || return 1
	sum=$(printf '%s\n' "$raw" | awk '{print tolower($1); exit}')
	valid_sha256 "$sum" || { echo "$pkg: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "$pkg: $now -> $new"; changed=1
}

look_brave() { look_brave_pkg brave brave-browser; }
look_brave_origin() { look_brave_pkg brave-origin brave-origin; }

look_enquadre() {
	t=srcpkgs/enquadre/template
	[ -f "$t" ] || return 0
	now=$(sed -n 's/^version=//p' "$t")
	new=$(latest_tag Microck/enquadre)
	if ! newer "$now" "$new"; then echo "enquadre: $now is the newest"; return; fi
	raw=$(curl -fsSL "https://github.com/Microck/enquadre/releases/download/v${new}/SHA256SUMS.txt") || return 1
	sum=$(printf '%s\n' "$raw" | awk -v f="enquadre-${new}-linux-amd64.tar.xz" '$2 == f { print tolower($1); exit }')
	valid_sha256 "$sum" || { echo "enquadre: invalid sha256 \"$sum\"" >&2; return 1; }
	sed -i "s/^version=.*/version=$new/; s/^revision=.*/revision=1/; s/^checksum=.*/checksum=$sum/" "$t"
	echo "enquadre: $now -> $new"; changed=1
}

changed=
run_check() { "$@" || echo "warning: $* failed; keeping current version" >&2; }
run_check look netbird netbirdio/netbird
run_check look genoma AkusenArcade/Genoma
run_check look wallpix thgilciffart2/wallpix
run_check look xb thgilciffart2/xb
run_check look macchina Macchina-CLI/macchina
run_check look_ly
run_check look_helium_loft
run_check look_helium
run_check look_bitwarden
run_check look_maple_mono
run_check look_paper_mono
run_check look_stix_two
run_check look_t3_code
run_check look_t3_code_nightly
run_check look_cider
run_check look_vesktop
run_check look_discord
run_check look_discord_ptb
run_check look_discord_canary
run_check look_discord_phoenix
run_check look_discord_phoenix_ptb
run_check look_discord_phoenix_canary
run_check look_ladybird
run_check look_elaris
run_check look_brave
run_check look_brave_origin
run_check look_enquadre
run_check look python3-proton-core ProtonVPN/python-proton-core
run_check look python3-proton-keyring-linux ProtonVPN/python-proton-keyring-linux
run_check look_proton_api_core
run_check look proton-vpn-daemon ProtonVPN/proton-vpn-daemon
run_check look proton-vpn-cli ProtonVPN/proton-vpn-cli
run_check look proton-vpn-gtk-app ProtonVPN/proton-vpn-gtk-app
[ -z "$changed" ] || git ls-remote https://github.com/void-linux/void-packages HEAD | cut -f1 > void-packages
