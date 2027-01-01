#!/usr/bin/env python3
"""Generate a minimal, official-style Void/Arch packages site for GitHub Pages."""

from __future__ import annotations

import html
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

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
        subs.append({"name": name, "short_desc": desc})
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
    """Return (tag, published_at, {pkgname: {filename, size, url, arch, version_rev}})."""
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
    by_pkg: dict[str, dict[str, object]] = {}
    for asset in data.get("assets", []):
        name = asset.get("name", "")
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
        }
    return tag, published, by_pkg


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

        def build_row(name: str, desc: str, parent: str | None) -> dict[str, object]:
            asset = assets.get(name)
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
                "restricted": restricted,
                "status": status,
                "size": int(asset["size"]) if asset else 0,
                "size_human": fmt_size(int(asset["size"])) if asset else "—",
                "filename": str(asset["filename"]) if asset else "",
                "download_url": str(asset["url"]) if asset else "",
                "template_url": f"{REPO_URL}/blob/main/srcpkgs/{parent or name}/template",
                "services": services if parent is None else [],
            }

        rows.append(build_row(pkgname, short_desc, None))
        for sub in parse_subpackages(text, short_desc):
            rows.append(build_row(sub["name"], sub["short_desc"], pkgname))

    rows.sort(key=lambda r: (1 if r["restricted"] else 0, str(r["name"]).lower()))
    return rows


def render_html(packages: list[dict[str, object]], tag: str, published_at: str) -> str:
    published_count = sum(1 for p in packages if p["status"] == "published")
    pending_count = sum(1 for p in packages if p["status"] == "pending")
    local_count = sum(1 for p in packages if p["status"] == "local")
    updated = published_at[:10] if published_at else datetime.now(timezone.utc).strftime("%Y-%m-%d")
    count_parts = [f"{published_count} published"]
    if pending_count:
        count_parts.append(f"{pending_count} building")
    if local_count:
        count_parts.append(f"{local_count} local-only")
    counts_str = ", ".join(count_parts)

    row_html: list[str] = []
    for p in packages:
        name = html.escape(str(p["name"]))
        ver = html.escape(str(p["version"]))
        arch = html.escape(str(p["arch"]))
        desc = html.escape(str(p["short_desc"]))
        lic = html.escape(str(p["license"]))
        size_h = html.escape(str(p["size_human"]))
        status = str(p["status"])
        homepage = html.escape(str(p["homepage"]))
        tpl_url = html.escape(str(p["template_url"]))
        dl_url = html.escape(str(p["download_url"]))
        fname = html.escape(str(p["filename"]))
        services = p["services"] if isinstance(p["services"], list) else []

        badge = ""
        if status == "local":
            badge = ' <span class="tag tag-local">local-only</span>'
        elif status == "pending":
            badge = ' <span class="tag tag-pending">building</span>'

        install_cmd = (
            f"xbps-src pkg {name}"
            if status == "local"
            else f"sudo xbps-install -S {name}"
        )
        svc_html = ""
        if services:
            svcs = " ".join(f"<code>sudo ln -s /etc/sv/{html.escape(s)} /var/service/</code>" for s in services)
            svc_html = f'<div class="detail-row"><span class="k">Service</span><span>{svcs}</span></div>'

        links = [f'<a href="{tpl_url}">template</a>']
        if homepage:
            links.append(f'<a href="{homepage}" rel="noopener">upstream</a>')
        if dl_url and fname:
            links.append(f'<a href="{dl_url}">{fname}</a>')

        search_blob = html.escape(
            f"{p['name']} {p['short_desc']} {p['license']} {p['version']} {status}".lower()
        )
        row_html.append(
            f"""<tr class="pkg-row" data-status="{status}" data-search="{search_blob}" tabindex="0">
  <td class="col-name"><button type="button" class="pkg-btn">{name}</button>{badge}</td>
  <td class="col-ver"><code>{ver}</code></td>
  <td class="col-arch">{arch}</td>
  <td class="col-desc">{desc}</td>
  <td class="col-lic">{lic}</td>
  <td class="col-size">{size_h}</td>
</tr>
<tr class="detail-tr" hidden>
  <td colspan="6">
    <div class="detail-box">
      <div class="detail-row"><span class="k">Install</span><span><code>{html.escape(install_cmd)}</code> <button type="button" class="copy-btn" data-copy="{html.escape(install_cmd)}">copy</button></span></div>
      {svc_html}
      <div class="detail-row"><span class="k">Links</span><span class="links">{" · ".join(links)}</span></div>
    </div>
  </td>
</tr>"""
        )

    setup_cmd = f"echo 'repository={DOWNLOAD_BASE}' | sudo tee /etc/xbps.d/20-void-repo.conf"
    release_link = (
        f'<a href="{REPO_URL}/releases/tag/{html.escape(tag)}">{html.escape(tag)}</a>'
        if tag
        else f'<a href="{REPO_URL}/releases/latest">latest</a>'
    )

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Packages — {html.escape(REPO_SLUG)}</title>
<style>
  :root {{
    --bg: #ffffff;
    --bg-alt: #f6f8f7;
    --fg: #1c2420;
    --muted: #5a6860;
    --border: #d8e0dc;
    --accent: #3d7556;
    --accent-bg: #eef5f1;
    --code-bg: #f1f4f2;
    --warn: #8a6418;
    --warn-bg: #faf4e4;
  }}
  @media (prefers-color-scheme: dark) {{
    :root {{
      --bg: #111412;
      --bg-alt: #171b18;
      --fg: #dde4e0;
      --muted: #8a9990;
      --border: #28302b;
      --accent: #5fa87f;
      --accent-bg: #19261f;
      --code-bg: #1b201d;
      --warn: #d9a94e;
      --warn-bg: #262013;
    }}
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    background: var(--bg);
    color: var(--fg);
    font: 14px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
  }}
  a {{ color: var(--accent); text-decoration: none; }}
  a:hover {{ text-decoration: underline; }}
  code {{
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 12.5px;
    background: var(--code-bg);
    padding: 1px 5px;
    border-radius: 3px;
  }}
  .wrap {{
    max-width: 1120px;
    margin: 0 auto;
    padding: 20px 18px 48px;
  }}
  header {{
    border-bottom: 2px solid var(--accent);
    padding-bottom: 12px;
    margin-bottom: 18px;
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: baseline;
    gap: 8px 16px;
  }}
  header h1 {{
    margin: 0;
    font-size: 20px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }}
  header h1 .sub {{
    font-weight: 400;
    color: var(--muted);
    font-size: 14px;
    margin-left: 8px;
  }}
  nav {{
    display: flex;
    gap: 14px;
    font-size: 13px;
  }}
  .setup {{
    background: var(--bg-alt);
    border: 1px solid var(--border);
    padding: 10px 12px;
    margin-bottom: 16px;
    font-size: 13px;
  }}
  .setup-line {{
    display: flex;
    align-items: center;
    gap: 8px;
    margin-bottom: 8px;
  }}
  .setup-line strong {{ white-space: nowrap; }}
  .setup-line code {{
    flex: 1 1 auto;
    min-width: 0;
    overflow-x: auto;
    white-space: nowrap;
    padding: 4px 8px;
  }}
  .meta {{
    color: var(--muted);
    font-size: 12.5px;
    display: flex;
    flex-wrap: wrap;
    gap: 6px 18px;
  }}
  .controls {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 10px 14px;
    margin-bottom: 10px;
  }}
  #q {{
    flex: 1 1 260px;
    max-width: 420px;
    padding: 6px 10px;
    font: inherit;
    color: var(--fg);
    background: var(--bg);
    border: 1px solid var(--border);
    border-radius: 3px;
  }}
  #q:focus {{ outline: 2px solid var(--accent); outline-offset: -1px; }}
  .filters {{
    display: flex;
    gap: 6px;
    font-size: 13px;
  }}
  .filters button {{
    background: transparent;
    color: var(--muted);
    border: 1px solid var(--border);
    padding: 4px 9px;
    border-radius: 3px;
    font: inherit;
    cursor: pointer;
  }}
  .filters button.active {{
    background: var(--accent-bg);
    color: var(--accent);
    border-color: var(--accent);
    font-weight: 600;
  }}
  .count {{
    margin-left: auto;
    color: var(--muted);
    font-size: 12.5px;
  }}
  .table-wrap {{
    overflow-x: auto;
    border: 1px solid var(--border);
  }}
  table {{
    width: 100%;
    border-collapse: collapse;
    font-size: 13.5px;
  }}
  thead th {{
    text-align: left;
    background: var(--bg-alt);
    color: var(--muted);
    font-weight: 600;
    font-size: 12px;
    text-transform: uppercase;
    letter-spacing: 0.03em;
    padding: 8px 10px;
    border-bottom: 1px solid var(--border);
    white-space: nowrap;
  }}
  tbody tr.pkg-row {{
    border-bottom: 1px solid var(--border);
    cursor: pointer;
  }}
  tbody tr.pkg-row:hover {{ background: var(--bg-alt); }}
  tbody td {{
    padding: 7px 10px;
    vertical-align: middle;
  }}
  .col-name {{ white-space: nowrap; }}
  .col-ver {{ white-space: nowrap; }}
  .col-arch {{ white-space: nowrap; color: var(--muted); font-size: 12.5px; }}
  .col-lic {{ white-space: nowrap; color: var(--muted); font-size: 12.5px; }}
  .col-size {{ white-space: nowrap; text-align: right; color: var(--muted); font-size: 12.5px; font-variant-numeric: tabular-nums; }}
  th.col-size {{ text-align: right; }}
  .pkg-btn {{
    all: unset;
    color: var(--accent);
    font-weight: 600;
    cursor: pointer;
  }}
  .pkg-btn:hover {{ text-decoration: underline; }}
  .tag {{
    display: inline-block;
    font-size: 11px;
    padding: 0 5px;
    margin-left: 5px;
    border-radius: 2px;
    vertical-align: middle;
  }}
  .tag-local {{ background: var(--warn-bg); color: var(--warn); }}
  .tag-pending {{ background: var(--accent-bg); color: var(--accent); }}
  tr.detail-tr {{ background: var(--bg-alt); border-bottom: 1px solid var(--border); }}
  .detail-box {{
    padding: 4px 2px;
    display: flex;
    flex-direction: column;
    gap: 6px;
    font-size: 13px;
  }}
  .detail-row {{
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    align-items: baseline;
  }}
  .detail-row .k {{
    min-width: 64px;
    color: var(--muted);
    font-weight: 600;
    font-size: 12px;
  }}
  .copy-btn {{
    background: var(--bg);
    color: var(--muted);
    border: 1px solid var(--border);
    padding: 1px 7px;
    border-radius: 3px;
    font-size: 11.5px;
    cursor: pointer;
  }}
  .copy-btn:hover {{ color: var(--fg); border-color: var(--accent); }}
  .empty {{
    padding: 20px;
    text-align: center;
    color: var(--muted);
    display: none;
  }}
  footer {{
    margin-top: 20px;
    color: var(--muted);
    font-size: 12px;
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    gap: 8px;
  }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <h1>void-repo <span class="sub">x86_64 glibc · signed XBPS packages</span></h1>
    <nav>
      <a href="{REPO_URL}">GitHub</a>
      <a href="{REPO_URL}/releases/latest">Releases</a>
      <a href="packages.json">JSON</a>
    </nav>
  </header>

  <section class="setup">
    <div class="setup-line">
      <strong>Add repo:</strong>
      <code>{html.escape(setup_cmd)}</code>
      <button type="button" class="copy-btn" data-copy="{html.escape(setup_cmd)}">copy</button>
    </div>
    <div class="meta">
      <span><strong>Key fingerprint:</strong> <code>{KEY_FINGERPRINT}</code></span>
      <span><strong>Release:</strong> {release_link} ({html.escape(updated)})</span>
      <span><strong>Packages:</strong> {counts_str}</span>
    </div>
  </section>

  <div class="controls">
    <input id="q" type="search" placeholder="Filter packages (press / to focus)…" autocomplete="off" spellcheck="false">
    <div class="filters" role="group" aria-label="Filter by availability">
      <button type="button" class="active" data-filter="all">All</button>
      <button type="button" data-filter="published">Published</button>
      <button type="button" data-filter="local">Local-only</button>
    </div>
    <span class="count" id="count">{len(packages)} packages</span>
  </div>

  <div class="table-wrap">
    <table>
      <thead>
        <tr>
          <th>Package</th>
          <th>Version</th>
          <th>Arch</th>
          <th>Description</th>
          <th>License</th>
          <th class="col-size">Size</th>
        </tr>
      </thead>
      <tbody id="rows">
        {"".join(row_html)}
      </tbody>
    </table>
    <div class="empty" id="empty">No packages match your filter.</div>
  </div>

  <footer>
    <span>Built daily via <code>xbps-src</code> from upstream releases. Click any row for install commands and links.</span>
    <span><a href="{REPO_URL}/actions">Build status</a></span>
  </footer>
</div>
<script>
(function () {{
  const q = document.getElementById("q");
  const rows = Array.from(document.querySelectorAll("tr.pkg-row"));
  const count = document.getElementById("count");
  const empty = document.getElementById("empty");
  const filterBtns = Array.from(document.querySelectorAll(".filters button"));
  let activeFilter = "all";

  function apply() {{
    const terms = q.value.trim().toLowerCase().split(/\\s+/).filter(Boolean);
    let shown = 0;
    for (const row of rows) {{
      const detail = row.nextElementSibling;
      const st = row.dataset.status;
      const matchFilter =
        activeFilter === "all" ||
        (activeFilter === "published" && st !== "local") ||
        (activeFilter === "local" && st === "local");
      const hay = row.dataset.search || "";
      const matchQuery = terms.every((t) => hay.includes(t));
      const vis = matchFilter && matchQuery;
      row.hidden = !vis;
      if (!vis && detail) detail.hidden = true;
      if (vis) shown++;
    }}
    count.textContent = shown + (shown === 1 ? " package" : " packages");
    empty.style.display = shown === 0 ? "block" : "none";
  }}

  q.addEventListener("input", apply);
  filterBtns.forEach((btn) => {{
    btn.addEventListener("click", () => {{
      activeFilter = btn.dataset.filter;
      filterBtns.forEach((b) => b.classList.toggle("active", b === btn));
      apply();
    }});
  }});

  rows.forEach((row) => {{
    function toggle() {{
      const detail = row.nextElementSibling;
      if (detail) detail.hidden = !detail.hidden;
    }}
    row.addEventListener("click", toggle);
    row.addEventListener("keydown", (e) => {{
      if (e.key === "Enter" || e.key === " ") {{ e.preventDefault(); toggle(); }}
    }});
  }});

  document.addEventListener("click", (e) => {{
    const btn = e.target.closest(".copy-btn");
    if (!btn) return;
    e.stopPropagation();
    const text = btn.dataset.copy || "";
    navigator.clipboard?.writeText(text).then(() => {{
      const prev = btn.textContent;
      btn.textContent = "copied";
      setTimeout(() => (btn.textContent = prev), 1200);
    }});
  }});

  document.addEventListener("keydown", (e) => {{
    if (e.key === "/" && document.activeElement !== q && !e.ctrlKey && !e.metaKey && !e.altKey) {{
      e.preventDefault();
      q.focus();
      q.select();
    }}
  }});

  const params = new URLSearchParams(location.search);
  if (params.get("q")) {{
    q.value = params.get("q");
    apply();
  }}
}})();
</script>
</body>
</html>
"""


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
