#!/usr/bin/env python3
"""Static checks for the moonroll site (docs/) and README.

Verifies the easy-to-break rules:
  * the five-piece set exists (home, guide, API, showcase, plus the rare escapement
    easter egg page) and every main page links every other main page;
  * default language, first-visit language hooks, four-state theme controls and
    IANA timezone selector, favicon data URI (xmlns + single quotes);
  * GitHub entry at the top and bottom of every page;
  * every relative asset referenced by a page exists (docs/engine is built in CI);
  * custom scrollbars: scrollbar-width / scrollbar-color only inside
    `@supports not selector(::-webkit-scrollbar)`;
  * no single-sided border combined with a radius, selection guards, drag guard,
    reduced-motion rule and trapezoid clip-path accent;
  * api.html renders every public name from the six package interfaces, no duplicate ids;
  * README carries the logo, four entry links and no template leftovers.

Exit code 0 when every check passes.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
GITHUB = "https://github.com/moonbitstack/moonroll"
PAGES = ["index.html", "guide.html", "api.html", "showcase.html"]
ALL_PAGES = PAGES + ["escapement.html"]
ASSETS = [
    "assets/site.css", "assets/site.js", "assets/kifu.css", "assets/showcase.js",
    "assets/logo.svg", "assets/logo-light.svg", "assets/favicon.svg",
]
PKGS = [
    ("moonroll", "src"),
    ("moonroll/spec", "src/spec"),
    ("moonroll/ggpo", "src/ggpo"),
    ("moonroll/repl", "src/repl"),
    ("moonroll/net", "src/net"),
    ("moonroll/quic", "src/quic"),
    ("moonroll/rtc", "src/rtc"),
    ("moonroll/laws", "src/laws"),
]

failures = []
checks = [0]


def ok(cond, message):
    checks[0] += 1
    if not cond:
        failures.append(message)


def strip_css_comments(css):
    return re.sub(r"/\*.*?\*/", "", css, flags=re.S)


def check_assets():
    for rel in ASSETS:
        path = DOCS / rel
        ok(path.is_file() and path.stat().st_size > 0, f"missing asset docs/{rel}")
    for page in ALL_PAGES:
        ok((DOCS / page).is_file(), f"missing page docs/{page}")
    ok("engine/" in (ROOT / ".gitignore").read_text(encoding="utf-8"), ".gitignore must ignore docs/engine/")
    ok("src/examples/" in (ROOT / ".moonignore").read_text(encoding="utf-8"), ".moonignore must exclude src/examples/")


def local_targets(text):
    refs = set()
    for attr in ("href", "src"):
        for m in re.finditer(rf'\b{attr}="([^"]+)"', text):
            value = m.group(1)
            if value.startswith(("http://", "https://", "data:", "mailto:", "#")):
                continue
            value = value.split("#", 1)[0].split("?", 1)[0]
            if value:
                refs.add(value)
    return refs


def check_pages():
    for page in PAGES:
        path = DOCS / page
        text = path.read_text(encoding="utf-8")
        name = f"docs/{page}"
        ok(text.startswith("<!DOCTYPE html>"), f"{name}: missing doctype")
        ok('<html lang="en">' in text, f"{name}: default lang must be en")
        ok('charset="utf-8"' in text, f"{name}: missing meta charset")
        ok('name="viewport"' in text, f"{name}: missing viewport meta")
        title = re.search(r"<title>([^<]+)</title>", text)
        ok(bool(title and title.group(1).strip()), f"{name}: missing title")
        ok("data-zh=" in text, f"{name}: no language hooks (data-zh)")
        ok('id="langBtn"' in text and 'id="themeBtn"' in text and 'id="themeMenu"' in text,
           f"{name}: missing language or theme controls")
        fav = re.search(r'<link rel="icon" href="(data:image/svg\+xml,[^"]+)">', text)
        ok(bool(fav), f"{name}: favicon must be a data URI")
        if fav:
            uri = fav.group(1)
            ok("xmlns%3D%27" in uri or "xmlns='" in uri, f"{name}: favicon data URI lacks xmlns")
            ok("%22" not in uri and '"' not in uri[len("data:image/svg+xml,"):],
               f"{name}: favicon data URI must use single quotes")
        head_html = text[: text.find("</header>")] if "</header>" in text else ""
        foot_html = text[text.rfind("<footer") :] if "<footer" in text else ""
        ok(GITHUB in head_html and GITHUB in foot_html, f"{name}: needs a GitHub entry in both header and footer")
        for target in PAGES:
            ok(target in text, f"{name}: does not link {target}")
        for asset in local_targets(text):
            if asset.startswith("engine/"):
                continue  # compiled in CI into docs/engine/ (gitignored)
            ok((DOCS / asset).is_file(), f"{name}: references missing local file {asset}")
        for mode in ("system", "light", "dark", "scheduled"):
            ok(f'name="theme-mode" value="{mode}"' in text, f"{name}: theme option {mode} missing")
        ok('id="tzSelect"' in text, f"{name}: timezone selector missing")
        ok("site.css" in text and "site.js" in text, f"{name}: shared CSS/JS not linked")
        for bad in ("CHANGE-ME", "lorem ipsum", "TODO", "Proposal 0", "Concept mock"):
            ok(bad.lower() not in text.lower(), f"{name}: leftover marker {bad!r}")
        if page == "index.html":
            ok("./engine/moonroll.js" in text, f"{name}: does not load the compiled engine")
            ok("mr_tape_scenario" in text, f"{name}: does not call the compiled rollback scenario")
        ids = re.findall(r'\bid="([^"]+)"', text)
        dup = sorted({i for i in ids if ids.count(i) > 1})
        ok(not dup, f"{name}: duplicate ids {dup}")

    # easter egg page: separate visual world, still linked back into the site
    egg = (DOCS / "escapement.html").read_text(encoding="utf-8")
    ok("data:image/svg+xml" in egg, "docs/escapement.html: favicon data URI missing")
    ok(GITHUB in egg[: egg.find("</header>")], "docs/escapement.html: header GitHub link missing")
    ok(GITHUB in egg[egg.rfind("<footer") :], "docs/escapement.html: footer GitHub link missing")
    for target in PAGES:
        ok(target in egg, f"docs/escapement.html: does not link {target}")
    for bad in ("CHANGE-ME", "Proposal 03", "Style proposal"):
        ok(bad.lower() not in egg.lower(), f"docs/escapement.html: leftover marker {bad!r}")
    for needle in ("dblclick", "contextmenu", "setRunning", "rewindThree"):
        ok(needle in egg, f"docs/escapement.html: missing interaction hook {needle}")
    ids = re.findall(r'\bid="([^"]+)"', egg)
    dup = sorted({i for i in ids if ids.count(i) > 1})
    ok(not dup, f"docs/escapement.html: duplicate ids {dup}")


def check_css():
    css = (DOCS / "assets" / "site.css").read_text(encoding="utf-8")
    bare = strip_css_comments(css)
    ok("font-variant-ligatures:no-contextual" in bare.replace(" ", ""), "site.css: ligatures must be disabled")
    outside = re.sub(r"@supports\s+not\s+selector\(::-webkit-scrollbar\)\s*\{(?:[^{}]|\{[^{}]*\})*\}", "", bare, flags=re.S)
    ok("scrollbar-width" not in outside, "site.css: scrollbar-width outside @supports not selector(::-webkit-scrollbar)")
    ok("scrollbar-color" not in outside, "site.css: scrollbar-color outside @supports not selector(::-webkit-scrollbar)")
    inside = re.search(r"@supports\s+not\s+selector\(::-webkit-scrollbar\)\s*\{(?:[^{}]|\{[^{}]*\})*\}", bare, flags=re.S)
    ok(bool(inside and "scrollbar-width" in inside.group(0)), "site.css: standard scrollbar fallback missing")
    ok("::-webkit-scrollbar" in bare, "site.css: custom webkit scrollbar missing")
    ok("html.at-top::-webkit-scrollbar-thumb" in css, "site.css: top-hidden thumb rule missing")
    ok("-webkit-user-select: none" in css and "user-select: none" in css, "site.css: selection guard missing")
    ok("prefers-reduced-motion: reduce" in css, "site.css: reduced-motion rule missing")
    ok("clip-path:polygon(00,100%8%,100%92%,0100%)" in bare.replace(" ", ""),
       "site.css: hairline trapezoid rule missing")
    for block in re.finditer(r"([^{}]+)\{([^{}]*)\}", bare):
        sel, decl = block.group(1).strip(), block.group(2)
        if re.search(r"border-(left|top)\s*:", decl) and re.search(r"border-radius\s*:\s*[^0]", decl):
            failures.append(f"site.css: single-sided border with radius in rule {sel[:60]!r}")
        checks[0] += 1
    # Kifu stylesheet must not bring standard scrollbar properties outside the fallback either.
    kifu = strip_css_comments((DOCS / "assets" / "kifu.css").read_text(encoding="utf-8"))
    ok("scrollbar-width" not in kifu and "scrollbar-color" not in kifu,
       "kifu.css: standard scrollbar properties must stay in site.css fallback")


def check_js():
    js = (DOCS / "assets" / "site.js").read_text(encoding="utf-8")
    for needle, label in [
        ("moonroll.theme", "theme storage key"),
        ("moonroll.tz", "timezone storage key"),
        ("moonroll.lang", "language storage key"),
        ("moonroll.egg", "easter egg storage key"),
        ("sessionStorage", "sessionStorage persistence"),
        ("Intl.supportedValuesOf", "IANA timezone list"),
        ("Math.random() < 0.05", "5% escapement easter egg chance"),
        ("escapement.html", "escapement redirect"),
        ("dragstart", "drag guard"),
        ('closest("pre")', "code-only Ctrl+A guard"),
        ("moonroll:lang", "language change event"),
        ("prefers-color-scheme", "system theme detection"),
    ]:
        ok(needle in js, f"site.js: missing {label} ({needle})")
    show = (DOCS / "assets" / "showcase.js").read_text(encoding="utf-8")
    for needle in ("engine/moonroll.js", "mr_kifu_reset", "mr_kifu_play", "mr_kifu_synctest"):
        ok(needle in show, f"showcase.js: missing {needle}")
    for needle in ("execCommand", "localStorage"):
        ok(needle not in js, f"site.js: unexpected {needle}")


def public_names(mbti_path):
    names = []
    text = mbti_path.read_text(encoding="utf-8")
    for raw in text.splitlines():
        s = raw.strip()
        m = re.match(r"pub fn (\w+)::(\w+)", s) or re.match(r"pub fn (\w+)\s*\(", s)
        if m:
            names.append(m.group(1))
            continue
        m = re.match(r"pub(?:\(all\)|\(open\))?\s+(?:struct|enum|trait)\s+(\w+)", s)
        if m:
            names.append(m.group(1))
            continue
        m = re.match(r"pub impl .+ for (\w+)", s)
        if m:
            names.append(m.group(1))
    # trait method declarations inside `pub(open) trait ... { fn name(Self)... }`
    for m in re.finditer(r"pub\(open\) trait \w+ \{(.*?)\}", text, flags=re.S):
        for line in m.group(1).splitlines():
            mm = re.match(r"\s*fn (\w+)\(", line)
            if mm:
                names.append(mm.group(1))
    return names


def check_api():
    api = (DOCS / "api.html").read_text(encoding="utf-8")
    for pkg, rel in PKGS:
        mbti = ROOT / rel / "pkg.generated.mbti"
        ok(mbti.is_file(), f"missing interface {rel}/pkg.generated.mbti")
        if not mbti.is_file():
            continue
        short = pkg.rsplit("/", 1)[-1]
        ok(f'id="pkg-{short}"' in api, f"api.html: package section {pkg} missing")
        for name in public_names(mbti):
            ok(name in api, f"api.html: public name {name} from {pkg} missing")
        ok(pkg in api, f"api.html: package path {pkg} missing")
    ids = re.findall(r'\bid="([^"]+)"', api)
    dup = sorted({i for i in ids if ids.count(i) > 1})
    ok(not dup, f"api.html: duplicate ids {dup}")
    ok("generated" in api.lower(), "api.html: should state it is generated")


def check_readme():
    path = ROOT / "README.md"
    ok(path.is_file(), "README.md missing")
    if not path.is_file():
        return
    text = path.read_text(encoding="utf-8")
    for link, label in [
        ("https://moonbitstack.github.io/moonroll/", "homepage"),
        ("https://moonbitstack.github.io/moonroll/guide.html", "guide"),
        ("https://moonbitstack.github.io/moonroll/api.html", "API"),
        ("https://mooncakes.io/docs/moonbitstack/moonroll", "mooncakes"),
    ]:
        ok(link in text, f"README.md: missing {label} link {link}")
    ok("docs/assets/logo.svg" in text, "README.md: logo not linked at the top")
    ok("```mbt" in text, "README.md: no MoonBit example")
    ok(text.index("docs/assets/logo.svg") < 1200, "README.md: logo should sit at the top")
    for bad in ("CHANGE-ME", "TODO", "Generated with", "Co-Authored-By", "AI authorship"):
        ok(bad.lower() not in text.lower(), f"README.md: leftover {bad!r}")


def check_isolation():
    for pkg in (ROOT / "src").rglob("moon.pkg"):
        rel = pkg.relative_to(ROOT).as_posix()
        if rel.startswith("src/rtc/"):
            continue
        text = pkg.read_text(encoding="utf-8")
        ok("moonrtc" not in text, f"{rel}: moonrtc must stay isolated to src/rtc/")


def main():
    check_assets()
    check_pages()
    check_css()
    check_js()
    check_api()
    check_isolation()
    check_readme()
    if failures:
        print(f"check_site: {len(failures)} failure(s) out of {checks[0]} checks")
        for f in failures:
            print("  -", f)
        return 1
    print(f"check_site: {checks[0]} checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
