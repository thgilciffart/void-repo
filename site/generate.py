#!/usr/bin/env python3
"""Generate a minimal, official-style Void/Arch packages site for GitHub Pages."""

from __future__ import annotations

import html
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from string import Template
from textwrap import dedent

ROOT = Path(__file__).resolve().parent.parent
SRCPKGS = ROOT / "srcpkgs"
REPO_SLUG = os.environ.get("GH_REPO", "thgilciffart2/void-repo")
REPO_URL = f"https://github.com/{REPO_SLUG}"
DOWNLOAD_BASE = f"{REPO_URL}/releases/latest/download"
KEY_FINGERPRINT = "83:88:16:d5:0e:20:88:bd:23:d1:56:8b:68:76:3b:cb"


def parse_var(text: str, name: str) -> str:
    m = re.search(rf'^{re.escape(name)}=("([^"]*)"|\'([^\']*)\'|([^\s#]*))', text, re.M)
    if not m:
        return ""
    return next((g for g in (m.group(2), m.group(3), m.group(4)) if g is not None), "")


def parse_subpackages(text: str, base_desc: str) -> list[dict[str, str]]:
    subs: list[dict[str, str]] = []
    for m in re.finditer(r'^([A-Za-z0-9._+-]+)_package\(\)\s*\{(.*?)^\}', text, re.M | re.S):
        name, body = m.group(1), m.group(2)
        desc = base_desc
        add = re.search(r'short_desc\+=\s*"([^"]*)"', body)
        rep = re.search(r'short_desc=\s*"([^"]*)"', body)
        if rep:
            desc = rep.group(1)
        elif add:
            desc = base_desc + add.group(1)
        subs.append({
            "name": name,
            "short_desc": desc,
            "depends": parse_var(dedent(body), "depends"),
            "conflicts": parse_var(dedent(body), "conflicts"),
        })
    return subs


def detect_services(pkg_dir: Path, text: str) -> list[str]:
    services: list[str] = []
    for m in re.finditer(r'\bvsv\s+([A-Za-z0-9._+-]+)', text):
        if m.group(1) not in services:
            services.append(m.group(1))
    if re.search(r'/etc/sv/ly', text) and "ly" not in services:
        services.append("ly")
    return services


def fetch_latest_release() -> tuple[str, str, dict[str, dict[str, object]]]:
    """Return (tag, updated_at, {pkgname: {filename, size, url, arch, version_rev, updated_at}})."""
    release_file = os.environ.get("RELEASE_JSON")
    data = None
    if release_file and Path(release_file).is_file():
        data = json.loads(Path(release_file).read_text(encoding="utf-8"))
    else:
        try:
            res = subprocess.run(
                ["gh", "release", "view", "-R", REPO_SLUG, "--json", "tagName,publishedAt,assets"],
                capture_output=True,
                text=True,
                timeout=20,
                check=True,
            )
            data = json.loads(res.stdout)
        except Exception:
            data = None

    if not data:
        return "", "", {}

    tag = data.get("tagName", "")
    published = data.get("publishedAt", "")
    newest_asset_time = ""
    by_pkg: dict[str, dict[str, object]] = {}
    for asset in data.get("assets", []):
        name = asset.get("name", "")
        asset_updated = asset.get("updatedAt") or ""
        if asset_updated > newest_asset_time:
            newest_asset_time = asset_updated
        if not name.endswith(".xbps"):
            continue
        m = re.match(r'^(.+)-([^-]+_\d+)\.([^.]+)\.xbps$', name)
        if not m:
            continue
        pkg, ver_rev, arch = m.group(1), m.group(2), m.group(3)
        by_pkg[pkg] = {
            "filename": name,
            "version_rev": ver_rev,
            "arch": arch,
            "size": asset.get("size", 0),
            "url": asset.get("url") or f"{DOWNLOAD_BASE}/{name}",
            "updated_at": asset_updated,
        }
    return tag, newest_asset_time or published, by_pkg


def fmt_size(num: int) -> str:
    if num <= 0:
        return "—"
    units = ["B", "KiB", "MiB", "GiB"]
    val = float(num)
    for u in units:
        if val < 1024 or u == units[-1]:
            return f"{val:.1f} {u}" if u != "B" else f"{int(val)} B"
        val /= 1024
    return f"{num} B"


def collect_packages(assets: dict[str, dict[str, object]]) -> list[dict[str, object]]:
    rows: list[dict[str, object]] = []
    for entry in sorted(SRCPKGS.iterdir(), key=lambda p: p.name.lower()):
        if entry.is_symlink() or not entry.is_dir():
            continue
        tpl = entry / "template"
        if not tpl.is_file():
            continue
        text = tpl.read_text(encoding="utf-8")
        pkgname = parse_var(text, "pkgname") or entry.name
        version = parse_var(text, "version")
        revision = parse_var(text, "revision") or "1"
        archs = parse_var(text, "archs") or "x86_64"
        short_desc = parse_var(text, "short_desc")
        license_str = parse_var(text, "license")
        homepage = parse_var(text, "homepage")
        restricted = parse_var(text, "restricted") == "yes"
        services = detect_services(entry, text)

        def read_notes(pkg_name: str, is_sub: bool) -> str:
            path = entry / (f"{pkg_name}.INSTALL.msg" if is_sub else "INSTALL.msg")
            if path.is_file():
                return path.read_text(encoding="utf-8").strip()
            return ""

        def build_row(name: str, desc: str, parent: str | None, depends: str, conflicts: str) -> dict[str, object]:
            asset = None if restricted else assets.get(name)
            depends = Template(depends).safe_substitute(
                sourcepkg=pkgname, version=version, revision=revision
            )
            conflicts = Template(conflicts).safe_substitute(
                sourcepkg=pkgname, version=version, revision=revision
            )
            tpl_ver = f"{version}_{revision}"
            live_ver = str(asset["version_rev"]) if asset else tpl_ver
            status = "local" if restricted else ("published" if asset else "pending")
            return {
                "name": name,
                "parent": parent or name,
                "version": live_ver,
                "template_version": tpl_ver,
                "arch": str(asset["arch"]) if asset else archs,
                "short_desc": desc,
                "license": license_str,
                "homepage": homepage,
                "maintainer": parse_var(text, "maintainer"),
                "depends": depends.split(),
                "conflicts": conflicts.split(),
                "makedepends": parse_var(text, "makedepends").split(),
                "restricted": restricted,
                "status": status,
                "size": int(asset["size"]) if asset else 0,
                "size_human": fmt_size(int(asset["size"])) if asset else "—",
                "filename": str(asset["filename"]) if asset else "",
                "download_url": str(asset["url"]) if asset else "",
                "template_url": f"{REPO_URL}/blob/main/srcpkgs/{parent or name}/template",
                "services": services if parent is None else [],
                "notes": read_notes(name, parent is not None),
            }

        rows.append(build_row(pkgname, short_desc, None, parse_var(text, "depends"), parse_var(text, "conflicts")))
        for sub in parse_subpackages(text, short_desc):
            rows.append(build_row(sub["name"], sub["short_desc"], pkgname, sub["depends"], sub["conflicts"]))

    rows.sort(key=lambda r: (1 if r["restricted"] else 0, str(r["name"]).lower()))
    return rows


def link(url: str, label: str) -> str:
    return f'<a href="{html.escape(url)}">{html.escape(label)}</a>'


def package_row(pkg: dict) -> str:
    name = pkg["name"]
    download = {"local": "Local only", "pending": "Unpublished"}.get(pkg["status"])
    if not download:
        download = link(pkg["download_url"], pkg["size_human"])
    return f"""<tr data-status="{pkg['status']}">
  <td>{link('#pkg-' + name, name)}</td>
  <td class="version">{html.escape(pkg['version'])}</td>
  <td class="description">{html.escape(pkg['short_desc'])}</td>
  <td class="arch">{html.escape(pkg['arch'])}</td>
  <td class="license">{html.escape(pkg['license'])}</td>
  <td class="download" data-size="{pkg['size']}">{download}</td>
</tr>"""


def package_details(pkg: dict, names: set[str]) -> str:
    name = pkg["name"]
    parent = pkg["parent"]
    fields = []

    def field(label: str, value_html: str) -> None:
        fields.append(f"<dt>{label}</dt><dd>{value_html}</dd>")

    def dependencies(items: list[str]) -> str:
        def dependency(item: str) -> str:
            base = re.split(r"[<>=]", item, maxsplit=1)[0]
            return link("#pkg-" + base, item) if base in names else html.escape(item)

        return ", ".join(dependency(item) for item in items)

    if pkg["status"] == "published":
        field("Download", link(pkg["download_url"], pkg["filename"]) + f" ({pkg['size_human']})")
        field("Install", f"<code>sudo xbps-install -S {html.escape(name)}</code>")
    else:
        if pkg["restricted"]:
            field("Availability", "Local build only (restricted)")
        else:
            field("Availability", "No binary in the latest release")
        field("Build locally", f"<code>./xbps-src pkg {html.escape(name)}</code>"
              ' &nbsp; <a href="#installation">Build instructions</a>')

    for service in pkg["services"]:
        field("Enable runit service", f"<code>sudo ln -s /etc/sv/{html.escape(service)} /var/service/</code>")

    if pkg["notes"]:
        field("Notes", f'<pre class="notes">{html.escape(pkg["notes"])}</pre>')

    field("Architecture", html.escape(pkg["arch"]))
    field("License", html.escape(pkg["license"]))
    if pkg["homepage"]:
        field("Upstream", link(pkg["homepage"], pkg["homepage"]))
    if parent != name:
        field("Source package", link("#pkg-" + parent, parent))
    field("Template", link(pkg["template_url"], f"srcpkgs/{parent}/template"))
    if pkg["template_version"] != pkg["version"]:
        field("Template version", html.escape(pkg["template_version"]))
    if pkg["conflicts"]:
        field("Conflicts", dependencies(pkg["conflicts"]))
    if pkg["depends"]:
        field("Dependencies", dependencies(pkg["depends"]))
    if pkg["makedepends"]:
        field("Build dependencies", dependencies(pkg["makedepends"]))

    return f"""<article id="pkg-{html.escape(name)}">
  <a href="#packages">← All packages</a>
  <h1>{html.escape(name)} <span>{html.escape(pkg['version'])}</span></h1>
  <p>{html.escape(pkg['short_desc'])}</p>
  <dl>{''.join(fields)}</dl>
</article>"""


def render_html(packages: list[dict[str, object]], tag: str, published_at: str) -> str:
    template = Template(Path(__file__).with_name("index.html").read_text(encoding="utf-8"))
    ordered = sorted(packages, key=lambda p: str(p["name"]).lower())
    names = {str(p["name"]) for p in packages}
    release = ""
    if tag:
        release = "Latest release: " + link(f"{REPO_URL}/releases/tag/{tag}", published_at[:10] or tag)
    return template.substitute(
        repo=html.escape(REPO_URL),
        title=html.escape(REPO_SLUG.split("/")[-1]),
        repository=html.escape(DOWNLOAD_BASE),
        fingerprint=KEY_FINGERPRINT,
        release=release,
        count=len(packages),
        rows="\n".join(package_row(pkg) for pkg in ordered),
        details="\n".join(package_details(pkg, names) for pkg in ordered),
    )


def main() -> int:
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "dist"
    out_dir.mkdir(parents=True, exist_ok=True)
    tag, published_at, assets = fetch_latest_release()
    packages = collect_packages(assets)
    (out_dir / "index.html").write_text(render_html(packages, tag, published_at), encoding="utf-8")
    (out_dir / "packages.json").write_text(
        json.dumps(
            {
                "repo": REPO_SLUG,
                "repository_url": DOWNLOAD_BASE,
                "key_fingerprint": KEY_FINGERPRINT,
                "release": tag,
                "published_at": published_at,
                "packages": packages,
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    print(f"Generated {out_dir / 'index.html'} ({len(packages)} packages, release={tag or 'none'})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
