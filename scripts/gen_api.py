#!/usr/bin/env python3
"""Generate docs/api.html from the package interfaces (pkg.generated.mbti) and
the `///` documentation comments in each package's sources.

Deterministic output: fixed package order, sorted members, LF endings, no timestamps.
CI re-runs this script and requires `git diff --exit-code docs/api.html` to be empty.
Every public value, type, field, method and trait implementation declared in an
interface file must be rendered, or the script fails.
"""
import html
import pathlib
import re
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "api.html"

PACKAGES = [
    ("moonroll", "src", "Root facade: session creation, checksum, delta helpers and SyncTest."),
    ("moonroll/spec", "src/spec", "Contracts shared by the engine and every transport adapter: snapshots, input packets, SimState and Transport."),
    ("moonroll/ggpo", "src/ggpo", "Input prediction, the bounded snapshot ring, rollback replay and SyncTest xorchecks."),
    ("moonroll/repl", "src/repl", "Server-authoritative replication helpers: XOR-RLE delta snapshots and interpolation."),
    ("moonroll/net", "src/net", "Input packet wire codec, loopback transport and zero-copy shared-memory transport."),
    ("moonroll/quic", "src/quic", "Native QUIC unreliable datagram and reliable stream rollback transport framing."),
    ("moonroll/drivers/rtc", "src/drivers/rtc", "Opt-in WebRTC DataChannel browser P2P rollback transport driver."),
    ("moonroll/laws", "src/laws", "Formally checked invariants for rollback windows, ring slots, delay bounds and snapshot lengths."),
]

DERIVED = {"equal", "not_equal", "to_repr", "output", "compare", "hash"}

BRAND_PATH = (
    "M384 416a32 32 0 0 1 32-32h256a32 32 0 0 1 0 64h-256a32 32 0 0 1-32-32z "
    "m32 160h256a32 32 0 0 0 0-64h-256a32 32 0 0 0 0 64z "
    "m512 192a128 128 0 0 1-128 128H352a128 128 0 0 1-128-128V256a64 64 0 1 0-128 0"
    "c0 22.944 19.328 38.496 19.52 38.624A32 32 0 0 1 76.832 345.6C72.192 342.176 32 310.4 32 256"
    "a128 128 0 0 1 128-128h544a128 128 0 0 1 128 128v416h32a32 32 0 0 1 19.2 6.4"
    "c4.8 3.456 44.8 35.168 44.8 89.6z "
    "m-542.976-74.08A32.256 32.256 0 0 1 416 672h352V256a64 64 0 0 0-64-64H270.752"
    "c11.328 19.424 17.28 41.504 17.248 64v512a64 64 0 0 0 128 0c0-22.976-19.328-38.496-19.52-38.624"
    "a31.264 31.264 0 0 1-11.424-35.456zM864 768a50.336 50.336 0 0 0-12.928-32h-376"
    "c3.2 10.368 4.864 21.12 4.864 32a127.296 127.296 0 0 1-17.184 64H800a64 64 0 0 0 64-64z"
)

BRAND_MARK = (
    '<svg viewBox="0 0 1024 1024" aria-hidden="true"><g transform="translate(32 0)" fill="currentColor">'
    f'<path d="{BRAND_PATH}"/></g></svg>'
)
BRAND_MARK_LIGHT = (
    '<svg viewBox="0 0 1024 1024" aria-hidden="true"><g transform="translate(32 0)" fill="#f2e9d4">'
    f'<path d="{BRAND_PATH}"/></g></svg>'
)


def esc(text):
    return html.escape(text, quote=True)


# ----------------------------------------------------------------- comments
def parse_comments(pkg_dir):
    docs = {}
    for path in sorted(pkg_dir.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")) or path.name.startswith("_"):
            continue
        buf = []
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.rstrip()
            stripped = line.strip()
            if stripped.startswith("///"):
                text = re.sub(r"^\s*///\|?\s?", "", line)
                if text:
                    buf.append(text)
                continue
            if not stripped or stripped.startswith("#") or stripped.startswith("//"):
                continue
            key = None
            m = re.match(r"pub fn (\w+)::(\w+)", stripped)
            if m:
                key = f"{m.group(1)}::{m.group(2)}"
            else:
                m = re.match(r"pub fn (\w+)\s*\(", stripped)
                if m:
                    key = m.group(1)
                else:
                    m = re.match(r"pub let (\w+)\s*:", stripped)
                    if m:
                        key = m.group(1)
                    else:
                        m = re.match(r"pub impl [^=]+ for (\w+)", stripped)
                        if m:
                            key = f"impl:{m.group(1)}"
                        else:
                            m = re.match(r"pub(?:\([a-z]+\))?\s+(?:struct|enum|trait|type)\s+(\w+)", stripped)
                            if m:
                                key = m.group(1)
            if key and buf:
                text = "\n".join(buf).strip()
                if text:
                    docs[key] = text
            buf = []
    return docs


# -------------------------------------------------------------------- mbti
def parse_mbti(mbti_path):
    values, types, impls = [], [], []
    cur = None
    in_block = False
    for raw in mbti_path.read_text(encoding="utf-8").splitlines():
        s = raw.strip()
        if in_block:
            if s == "}":
                in_block = False
                continue
            if s and cur is not None:
                cur["members"].append(s)
            continue
        if not s or s.startswith("//"):
            continue
        m = re.match(r"pub(?:\([a-z]+\))?\s+(struct|enum)\s+(\w+)\s*\{", s)
        if m:
            cur = {"kind": m.group(1), "name": m.group(2), "members": [], "methods": [], "vis": s.split(" ", 1)[0]}
            types.append(cur)
            in_block = True
            continue
        m = re.match(r"pub(?:\([a-z]+\))?\s+(struct|enum)\s+(\w+)\s*$", s)
        if m:
            cur = {"kind": m.group(1), "name": m.group(2), "members": [], "methods": [], "vis": s.split(" ", 1)[0]}
            types.append(cur)
            continue
        m = re.match(r"pub\(open\)\s+trait\s+(\w+)\s*\{", s)
        if m:
            cur = {"kind": "trait", "name": m.group(1), "members": [], "methods": []}
            types.append(cur)
            in_block = True
            continue
        m = re.match(r"pub fn (\w+)::(\w+)\((.*)$", s)
        if m:
            owner = next((t for t in types if t["name"] == m.group(1)), None)
            if owner is not None and owner["kind"] != "trait":
                owner["methods"].append({"name": m.group(2), "sig": s})
            elif owner is not None:
                owner["methods"].append({"name": m.group(2), "sig": s})
            else:
                values.append({"kind": "fn", "name": f"{m.group(1)}::{m.group(2)}", "sig": s})
            continue
        m = re.match(r"pub fn (\w+)\((.*)$", s)
        if m:
            values.append({"kind": "fn", "name": m.group(1), "sig": s})
            continue
        m = re.match(r"pub let (\w+)\s*:(.*)$", s)
        if m:
            values.append({"kind": "let", "name": m.group(1), "sig": s})
            continue
        m = re.match(r"pub impl (.+) for (\w+)\s*$", s)
        if m:
            impls.append({"trait": m.group(1), "for": m.group(2), "sig": s})
            continue
    for t in types:
        t["methods"] = sorted([m for m in t["methods"] if m["name"] not in DERIVED], key=lambda m: m["name"])
        t["members"] = sorted(t["members"])
    values.sort(key=lambda v: v["name"])
    types.sort(key=lambda t: t["name"])
    impls.sort(key=lambda i: (i["for"], i["trait"]))
    return values, types, impls


def declared_names(mbti_path):
    names = set()
    in_block = False
    for raw in mbti_path.read_text(encoding="utf-8").splitlines():
        s = raw.strip()
        if in_block:
            if s == "}":
                in_block = False
            continue
        if not s or s.startswith("//"):
            continue
        m = re.match(r"pub(?:\(all\)|\(open\))?\s+(?:struct|enum|trait|type)\s+(\w+)", s)
        if m:
            names.add("t:" + m.group(1))
            if s.endswith("{"):
                in_block = True
            continue
        m = re.match(r"pub fn (\w+)::(\w+)", s)
        if m:
            names.add(f"m:{m.group(1)}::{m.group(2)}")
            continue
        m = re.match(r"pub fn (\w+)\s*\(", s)
        if m:
            names.add("v:" + m.group(1))
            continue
        m = re.match(r"pub let (\w+)\s*:", s)
        if m:
            names.add("v:" + m.group(1))
            continue
        m = re.match(r"pub impl (.+) for (\w+)\s*$", s)
        if m:
            names.add(f"i:{m.group(2)}")
    return names


def rendered_names(values, types, impls):
    names = set()
    for v in values:
        if "::" in v["name"]:
            names.add("m:" + v["name"])
        else:
            names.add("v:" + v["name"])
    for t in types:
        names.add("t:" + t["name"])
        for m in t["methods"]:
            names.add(f"m:{t['name']}::{m['name']}")
    for i in impls:
        names.add("i:" + i["for"])
    return names


# ------------------------------------------------------------------ render
def sig_html(sig, fn_name=None):
    s = esc(sig)
    s = s.replace("-&gt;", '<span class="kw">-&gt;</span>')
    if fn_name:
        target = esc(fn_name)
        if target + "(" in s:
            s = s.replace(target + "(", f'<span class="fn">{target}</span>(', 1)
        else:
            s = s.replace(target, f'<span class="fn">{target}</span>', 1)
    s = re.sub(
        r"^(pub\(all\)|pub\(open\)|pub)\s+(struct|enum|trait|fn|impl|let)\b",
        r'<span class="kw">\1 \2</span>',
        s,
    )
    return s


def render_desc(text):
    if not text:
        return ""
    out = []
    for chunk in re.split(r"\n\s*\n", text.strip()):
        chunk = re.sub(r"\s*\n\s*", " ", chunk)
        chunk = esc(chunk)
        chunk = re.sub(r"`([^`]+)`", r"<code>\1</code>", chunk)
        out.append(f'<p class="api-desc">{chunk}</p>')
    return "\n".join(out)


def favicon_uri():
    svg = (ROOT / "docs" / "assets" / "favicon.svg").read_text(encoding="utf-8").strip()
    return "data:image/svg+xml," + urllib.parse.quote(svg, safe="':/=,.()-_")


def build():
    favicon = favicon_uri()
    toc_parts = []
    body_parts = []
    summary = []
    for pkg, rel_dir, intro in PACKAGES:
        pkg_dir = ROOT / rel_dir
        mbti = pkg_dir / "pkg.generated.mbti"
        if not mbti.is_file():
            raise SystemExit(f"missing interface {mbti}")
        docs = parse_comments(pkg_dir)
        values, types, impls = parse_mbti(mbti)
        missing = declared_names(mbti) - rendered_names(values, types, impls)
        if missing:
            raise SystemExit(f"{mbti}: not rendered: {', '.join(sorted(missing))}")
        short = pkg.rsplit("/", 1)[-1]
        slug = "pkg-" + short
        toc_parts.append(f'<a class="toc-pkg" href="#{slug}">{esc(pkg)}</a>')
        sec = [
            f'<section class="api-pkg" id="{slug}">',
            f"<h2>{esc(pkg)}</h2>",
            f'<p class="api-intro">{esc(intro)}</p>',
        ]
        impl_by_type = {}
        for i in impls:
            impl_by_type.setdefault(i["for"], []).append(i)

        if values:
            sec.append('<div class="api-group-title">Values</div>')
            for v in values:
                anchor = f"{short}-v-{v['name'].replace('::', '-')}"
                toc_parts.append(f'<a href="#{anchor}">{esc(v["name"])}</a>')
                doc = docs.get(v["name"], "")
                if not doc:
                    raise SystemExit(f"{mbti}: missing /// documentation for {v['name']}")
                sig = sig_html(v["sig"], v["name"])
                sec.append(
                    f'<div class="api-item" id="{anchor}"><div class="api-sig">{sig}</div>'
                    f'{render_desc(doc)}<a class="api-back" href="#main">&uarr; top</a></div>'
                )

        if types:
            sec.append('<div class="api-group-title">Types and traits</div>')
            for t in types:
                anchor = f"{short}-t-{t['name']}"
                toc_parts.append(f'<a href="#{anchor}">{esc(t["name"])}</a>')
                kindword = t.get("vis", "pub(all)") + " " + t["kind"] if t["kind"] != "trait" else "pub(open) trait"
                doc = docs.get(t["name"], "")
                if not doc:
                    raise SystemExit(f"{mbti}: missing /// documentation for {t['name']}")
                sec.append(
                    f'<div class="api-item" id="{anchor}"><div class="api-sig">'
                    f'<span class="kw">{kindword}</span> <span class="fn">{esc(t["name"])}</span></div>'
                )
                sec.append(render_desc(doc))
                if t["members"]:
                    sec.append('<div class="api-members">')
                    for mbr in t["members"]:
                        sec.append(f'<div class="api-sig api-sig--member">{esc(mbr)}</div>')
                    sec.append("</div>")
                for imp in impl_by_type.get(t["name"], []):
                    doc_i = docs.get(f"impl:{t['name']}", "")
                    sec.append(
                        f'<div class="api-impl"><div class="api-impl-sig">{sig_html(imp["sig"])}</div>'
                        f'{render_desc(doc_i)}</div>'
                    )
                for m in t["methods"]:
                    manchor = f"{short}-m-{t['name']}-{m['name']}"
                    toc_parts.append(f'<a class="toc-sub" href="#{manchor}">{esc(t["name"])}.{esc(m["name"])}</a>')
                    docm = docs.get(f"{t['name']}::{m['name']}", "")
                    if not docm:
                        raise SystemExit(f"{mbti}: missing /// documentation for {t['name']}::{m['name']}")
                    sig = sig_html(m["sig"], m["name"])
                    sec.append(
                        f'<div class="api-item" id="{manchor}"><div class="api-sig">{sig}</div>'
                        f'{render_desc(docm)}<a class="api-back" href="#main">&uarr; top</a></div>'
                    )
                sec.append("</div>")
        sec.append("</section>")
        body_parts.append("\n".join(sec))
        summary.append(f"{pkg}: {len(values)} values, {len(types)} types, {len(impls)} impls")

    page = TEMPLATE.replace("{{FAVICON}}", favicon)
    page = page.replace("{{BRAND_SVG}}", BRAND_MARK).replace("{{BRAND_SVG_LIGHT}}", BRAND_MARK_LIGHT)
    page = page.replace("{{TOC}}", "\n".join(toc_parts)).replace("{{BODY}}", "\n".join(body_parts))
    OUT.write_text(page, encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(ROOT).as_posix()}")
    for line in summary:
        print("  " + line)


TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>API reference — moonroll</title>
<meta name="description" content="Every public value, type, field, method, trait and trait implementation in moonroll, generated from the package interfaces and documentation comments.">
<link rel="icon" href="{{FAVICON}}">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Archivo:ital,wght@0,400;0,500;0,600;0,700;0,800;0,900;1,500&family=IBM+Plex+Mono:wght@400;500;600&family=Instrument+Serif:ital@0;1&display=swap" rel="stylesheet">
<link rel="stylesheet" href="assets/site.css">
<script defer src="assets/site.js"></script>
</head>
<body data-page="api">
<a class="skip" href="#main" data-zh="跳到正文">Skip to content</a>
<header class="topbar-wrap">
  <div class="wrap topbar">
    <a class="brand" href="index.html" aria-label="moonroll home">
      <span data-logo>{{BRAND_SVG}}</span>
      <div><span class="word">moonroll</span><span class="tag">State recorder · since frame 0000</span></div>
    </a>
    <nav class="nav" aria-label="Primary">
      <a href="index.html" data-zh="录音机">Recorder</a>
      <a href="guide.html" data-zh="指南">Guide</a>
      <a class="on" href="api.html" data-zh="API">API</a>
      <a href="showcase.html" data-zh="展示台">Showcase</a>
      <a href="https://github.com/moonbitstack/moonroll" target="_blank" rel="noopener">GitHub ↗</a>
    </nav>
    <div class="tools">
      <button class="tool-btn" id="themeBtn" type="button" aria-expanded="false" aria-controls="themeMenu" data-zh="显示">Display</button>
      <button class="tool-btn" id="langBtn" type="button" aria-label="Switch language">中文</button>
      <div class="theme-panel" id="themeMenu" hidden>
        <h4 data-zh="外观模式">Appearance</h4>
        <label class="theme-opt"><input type="radio" name="theme-mode" value="system" checked><span><b data-zh="跟随系统">System</b><span data-zh="首次访问默认，跟随系统深浅色">First visit follows the OS</span></span></label>
        <label class="theme-opt"><input type="radio" name="theme-mode" value="light"><span><b data-zh="白昼 · 铝牌">Light · Aluminum</b><span data-zh="纸面桌台与拉丝铝面板">Paper desk, aluminum panels</span></span></label>
        <label class="theme-opt"><input type="radio" name="theme-mode" value="dark"><span><b data-zh="暗夜 · 胡桃木">Dark · Walnut</b><span data-zh="胡桃木桌台与琥珀灯">Walnut desk, amber lamps</span></span></label>
        <label class="theme-opt"><input type="radio" name="theme-mode" value="scheduled"><span><b data-zh="定时切换">Scheduled</b><span data-zh="所选时区 07:00–19:00 为白昼，其余为暗夜">Light 07:00–19:00 in the selected zone</span></span></label>
        <div class="tz-row"><label for="tzSelect" data-zh="时区（IANA）">Time zone (IANA)</label><select id="tzSelect" aria-label="IANA time zone"></select></div>
      </div>
    </div>
  </div>
</header>

<main id="main">
  <header class="doc-head">
    <div class="wrap">
      <p class="crumb"><a href="index.html">Recorder</a> / <span data-zh="API 参考">API reference</span></p>
      <div class="eyebrow" data-zh="由接口文件生成">Generated from the interface files</div>
      <h1 data-zh="全部公开表面。">The whole surface.</h1>
      <p class="lead" data-zh="六个包的每一个公开值、类型、字段、方法与 trait 实现，按包分组并附上说明与默认参数。本页由 <code>scripts/gen_api.py</code> 从各包 <code>pkg.generated.mbti</code> 与源码中的 <code>///</code> 注释生成；CI 重跑后要求 git diff 为空。">Every public value, type, field, method and trait implementation across the six packages, grouped by package with defaults and semantics. Generated by <code>scripts/gen_api.py</code> from each package's <code>pkg.generated.mbti</code> and <code>///</code> comments; CI re-runs the script and requires an empty diff.</p>
    </div>
  </header>

  <div class="wrap api-layout">
    <aside class="api-toc scroll" aria-label="API contents">
{{TOC}}
    </aside>
    <div class="api-content">
{{BODY}}
    </div>
  </div>
</main>

<footer class="site-foot">
  <div class="wrap">
    <div class="foot">
      <div>
        <div class="fbrand">{{BRAND_SVG_LIGHT}}<span class="word">moonroll</span></div>
        <p>Deterministic frame-sync and GGPO-style rollback netcode in pure MoonBit: snapshots, SyncTest xxhash64 checks, XOR-RLE delta replication and an open Transport contract.</p>
      </div>
      <div class="foot-cols">
        <div><b>Recorder</b><a href="index.html">Overview</a><a href="guide.html">Guide</a><a href="showcase.html">Kifu board</a></div>
        <div><b>Reference</b><a href="api.html">API</a><a href="https://github.com/moonbitstack/moonroll" target="_blank" rel="noopener">GitHub ↗</a><a href="https://mooncakes.io/docs/moonbitstack/moonroll" target="_blank" rel="noopener">mooncakes ↗</a></div>
      </div>
    </div>
    <div class="foot-bot"><span>moonroll · MR-16 · 16-frame ring</span><span>Generated from pkg.generated.mbti</span></div>
  </div>
</footer>
</body>
</html>
"""


if __name__ == "__main__":
    build()
