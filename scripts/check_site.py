"""Check the documentation site's structure and static guarantees.

Run from the repository root:

    python scripts/check_site.py

This complements gen_api.py (which regenerates docs/api.html from the interface
files) and check_snippets.py (which compiles every MoonBit block). Here we check
the things a generator cannot: all four pages exist, every page carries the shared
navigation and repository links, internal anchors resolve, the favicon has
`xmlns` and single-quoted attributes, the stylesheet keeps scrollbar, selection
and radius rules, and the generated numbers match the source tree.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
PAGES = ["index.html", "guide.html", "api.html", "showcase.html"]
REPO = "https://github.com/moonbitstack/moonpgq"
CJK = re.compile(r"[\u3400-\u9fff\uf900-\ufaff]")
ID_RE = re.compile(r'\bid="([^"]+)"')
HREF_RE = re.compile(r'\b(?:href|src)="([^"]+)"')


def fail(message):
    print("check_site: " + message, file=sys.stderr)
    return 1


def check_css():
    errors = []
    path = DOCS / "assets" / "site.css"
    if not path.exists():
        return ["assets/site.css is missing"]
    css = path.read_text(encoding="utf-8")

    # Standard scrollbar properties are only allowed inside the fallback block.
    def strip_fallback(text):
        marker = "@supports not selector(::-webkit-scrollbar)"
        while marker in text:
            start = text.index(marker)
            brace = text.index("{", start)
            depth = 0
            end = brace
            while end < len(text):
                if text[end] == "{":
                    depth += 1
                elif text[end] == "}":
                    depth -= 1
                    if depth == 0:
                        break
                end += 1
            text = text[:start] + text[end + 1:]
        return text

    outside = strip_fallback(css)
    for prop in ("scrollbar-width", "scrollbar-color"):
        if prop in outside:
            errors.append(f"{prop} appears outside @supports not selector(::-webkit-scrollbar)")
    if "::-webkit-scrollbar" not in css:
        errors.append("custom webkit scrollbar rules are missing")
    if "user-select: none" not in css and "-webkit-user-select: none" not in css:
        errors.append("the non-interactive page does not disable selection")
    if "user-select: text" not in css:
        errors.append("code and inputs do not re-enable selection")
    if "font-variant-ligatures: no-contextual" not in css:
        errors.append("contextual ligatures are not disabled")
    if "prefers-reduced-motion" not in css:
        errors.append("prefers-reduced-motion is not respected")
    for rule in re.finditer(r"([^{}]+)\{([^{}]*)\}", css):
        selector, body = rule.group(1).strip(), rule.group(2)
        if re.search(r"border-(left|top)\s*:", body) and "border-radius" in body:
            errors.append(f"single-side accent border with radius: {selector.splitlines()[-1].strip()}")
    return errors


def check_logo():
    errors = []
    path = DOCS / "assets" / "logo.svg"
    if not path.exists():
        return ["assets/logo.svg is missing"]
    text = path.read_text(encoding="utf-8")
    for needle in ('xmlns="http://www.w3.org/2000/svg"', "viewBox=", "radialGradient", "<circle", "stroke-linecap", "#FFFDF6"):
        if needle not in text:
            errors.append(f"logo.svg lacks {needle}")
    if "<rect" in text:
        errors.append("logo.svg uses a rectangular container")
    if "#E65256" in text.upper():
        errors.append("logo.svg still carries the red reference accent")
    return errors


def check_pages():
    errors = []
    generated = {}
    for name in PAGES:
        path = DOCS / name
        if not path.exists():
            errors.append(f"{name} is missing")
            continue
        text = path.read_text(encoding="utf-8")
        generated[name] = text
        if not re.search(r'<html[^>]*\blang="en"', text):
            errors.append(f"{name}: html lang is not en")
        if '<meta charset="utf-8">' not in text:
            errors.append(f"{name}: charset meta is missing")
        if 'name="viewport"' not in text:
            errors.append(f"{name}: viewport meta is missing")
        if not re.search(r"<title>[^<]+</title>", text):
            errors.append(f"{name}: title is missing")
        if CJK.search(text):
            errors.append(f"{name}: contains CJK text")
        if 'class="site-header"' not in text:
            errors.append(f"{name}: site header is missing")
        if 'class="site-footer"' not in text:
            errors.append(f"{name}: site footer is missing")
        if 'href="assets/site.css"' not in text:
            errors.append(f"{name}: site.css is not linked")
        if 'src="assets/site.js"' not in text:
            errors.append(f"{name}: site.js is not loaded")
        if 'src="assets/logo.svg"' not in text:
            errors.append(f"{name}: logo is not shown in the header")
        favicon = re.search(r'<link rel="icon"[^>]*href="([^"]+)"', text)
        if not favicon:
            errors.append(f"{name}: favicon is missing")
        else:
            href = favicon.group(1)
            if "data:image/svg+xml" not in href or "xmlns='http://www.w3.org/2000/svg'" not in href or '"' in href:
                errors.append(f"{name}: favicon data URI lacks xmlns or single-quoted attributes")
            if "%23fffdf6" not in href.lower():
                errors.append(f"{name}: favicon does not carry the white seal hub")
        header = re.search(r'<header class="site-header".*?</header>', text, re.S)
        footer = re.search(r'<footer class="site-footer".*?</footer>', text, re.S)
        if not header or REPO not in header.group(0):
            errors.append(f"{name}: header lacks the GitHub repository link")
        if not footer or REPO not in footer.group(0):
            errors.append(f"{name}: footer lacks the GitHub repository link")
        for target in ("index.html", "guide.html", "api.html", "showcase.html"):
            if f'href="{target}"' not in text:
                errors.append(f"{name}: navigation lacks {target}")
        if 'href="https://moonbitstack.github.io/moonpgq/"' in text:
            errors.append(f"{name}: unexpected absolute homepage link")
        # Internal links and assets resolve.
        ids = set(ID_RE.findall(text))
        for href in HREF_RE.findall(text):
            if href.startswith(("http://", "https://", "mailto:", "data:")):
                continue
            if href.startswith("#"):
                if href[1:] not in ids:
                    errors.append(f"{name}: unresolved anchor {href}")
                continue
            target, _, fragment = href.partition("#")
            if target.endswith((".html", ".css", ".js", ".svg")):
                file = DOCS / target
                if not file.exists():
                    errors.append(f"{name}: missing asset {target}")
                elif fragment:
                    target_text = generated.get(target, file.read_text(encoding="utf-8"))
                    if f'id="{fragment}"' not in target_text:
                        errors.append(f"{name}: unresolved cross-page anchor {href}")
    return errors


def check_numbers(generated):
    errors = []
    version = re.search(r'^version\s*=\s*"([^"]+)"', (ROOT / "moon.mod").read_text(encoding="utf-8"), re.M).group(1)
    sys.path.insert(0, str(ROOT / "scripts"))
    import gen_api

    public_items = 0
    for _, folder, _, _ in gen_api.PACKAGES:
        if folder == "conformance":
            continue
        items = gen_api.parse_mbti(folder)
        public_items += len([item for item in items if item["kind"] != "impl"])
    for name in ("index.html", "guide.html", "showcase.html"):
        text = generated.get(name, (DOCS / name).read_text(encoding="utf-8"))
        for key, want in (
            ("version", version),
            ("items", str(public_items)),
            ("packages", "8"),
            ("dialects", "3"),
            ("targets", "4"),
        ):
            for match in re.finditer(rf"<!--\s*{key}\s*-->(.*?)<!--\s*/\s*{key}\s*-->", text, re.S):
                value = match.group(1).strip()
                if value != want:
                    errors.append(f"{name}: {key} marker says {value!r}, expected {want!r}")
    api = generated.get("api.html", "")
    count = f"8 packages · {public_items} public items"
    if count not in api:
        errors.append("api.html: coverage count does not match the interface files")
    if f"<strong>{version}</strong>" not in api:
        errors.append("api.html: version marker does not match moon.mod")
    return errors


def check_guide_outputs(text):
    errors = []
    code_blocks = list(re.finditer(r'<pre[^>]*data-lang="(?:mbt|moonbit)"[^>]*>', text))
    outputs = [m.start() for m in re.finditer(r'class="output-plate"', text)]
    for index, block in enumerate(code_blocks):
        next_block = code_blocks[index + 1].start() if index + 1 < len(code_blocks) else len(text)
        if not any(block.end() < pos < next_block for pos in outputs):
            errors.append("guide.html: a MoonBit block has no output block after it")
    return errors


def check_assets():
    errors = []
    for name in ("hero-constellation.svg", "workbench.js", "site.js", "site.css", "logo.svg"):
        if not (DOCS / "assets" / name).exists():
            errors.append(f"assets/{name} is missing")
    css = (DOCS / "assets" / "site.css").read_text(encoding="utf-8")
    if 'url("hero-constellation.svg")' not in css:
        errors.append("site.css does not use the hero constellation art")
    for needle in (".finish-trigger .finish-label", "white-space: nowrap", ".tok-kw", ".code-line .ind"):
        if needle not in css:
            errors.append(f"site.css lacks {needle!r}")
    dark_markers = [
        ("floating header", r'html\[data-theme="dark"\] \.site-header\s*\{'),
        ("console workbench", r'grid-template-areas:\s*"top top"\s*"tabs body"'),
        ("spectral dialect rows", r'html\[data-theme="dark"\] \.tongue\s*\{'),
        ("guide chapter rail", r'html\[data-theme="dark"\] \.doc-side\s*\{'),
        ("search pill", r'html\[data-theme="dark"\] \.api-filter\s*\{'),
        ("centred cta", r'html\[data-theme="dark"\] \.cta-inner\s*\{'),
        ("package cards", r'html\[data-theme="dark"\] \.package-index\s*\{'),
    ]
    for label, pattern in dark_markers:
        if not re.search(pattern, css):
            errors.append(f"site.css lacks the independent dark layout for: {label}")
    script = (DOCS / "assets" / "site.js").read_text(encoding="utf-8")
    for needle in ('pre[data-lang="mbt"]', "highlightMoonBitLine", "tok-"):
        if needle not in script:
            errors.append(f"site.js lacks {needle!r}")
    workbench = (DOCS / "assets" / "workbench.js").read_text(encoding="utf-8")
    if "fitQuery" not in workbench:
        errors.append("workbench.js does not fit the query box to multiline queries")
    for name in PAGES:
        path = DOCS / name
        if path.exists() and "data-read-progress" not in path.read_text(encoding="utf-8"):
            errors.append(f"{name}: reading progress element is missing")
    return errors


def check_workbench():
    errors = []
    for name in ("index.html", "showcase.html"):
        text = (DOCS / name).read_text(encoding="utf-8")
        if "data-workbench" not in text:
            errors.append(f"{name}: workbench mount is missing")
        if 'src="assets/workbench.js"' not in text:
            errors.append(f"{name}: workbench.js is not loaded")
        for dialect in ("gremlin", "cypher", "gql"):
            if f'data-dialect="{dialect}"' not in text:
                errors.append(f"{name}: dialect tab {dialect} is missing")
    script = (DOCS / "assets" / "workbench.js").read_text(encoding="utf-8")
    if "../engine/moonpgq.js" not in script:
        errors.append("workbench.js does not import the compiled MoonBit engine")
    if "runEngine" not in script:
        errors.append("workbench.js never calls the compiled engine")
    ignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
    if "docs/engine/" not in ignore:
        errors.append(".gitignore does not exclude docs/engine/")
    moonignore = (ROOT / ".moonignore").read_text(encoding="utf-8")
    if "src/examples/" not in moonignore:
        errors.append(".moonignore does not exclude src/examples/")
    return errors


def main():
    errors = []
    errors += check_css()
    errors += check_logo()
    errors += check_assets()
    errors += check_pages()
    generated = {name: (DOCS / name).read_text(encoding="utf-8") for name in PAGES if (DOCS / name).exists()}
    errors += check_numbers(generated)
    if "guide.html" in generated:
        errors += check_guide_outputs(generated["guide.html"])
    errors += check_workbench()
    for name in PAGES:
        path = DOCS / name
        if path.exists():
            text = path.read_text(encoding="utf-8")
            # Code samples on the home and guide pages must stay in English.
            if CJK.search(text):
                errors.append(f"{name}: CJK text in page")
    if errors:
        for error in errors:
            print("check_site: " + error, file=sys.stderr)
        raise SystemExit(1)
    print("check_site: 4 pages, CSS, logo, numbers and workbench wiring pass")


if __name__ == "__main__":
    main()
