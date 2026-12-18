"""Generate docs/api.html from the package interfaces and `///` comments.

Run from the repository root:

    python scripts/gen_api.py

The page is committed; the docs workflow regenerates it and fails when the
result differs. The generator lists every public entry of every
`pkg.generated.mbti`, fills the site's version and item-count markers, and
refuses to write a page that drops an entry or an entry that has no doc.
"""

import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
DOCS = ROOT / "docs"

PACKAGES = [
    (
        "moonpgq",
        "",
        "moonbitstack/moonpgq",
        "Values, elements, the store contract, the traversal plan and the step engine. "
        "Everything the language front ends and stores share lives here.",
    ),
    (
        "gremlin",
        "gremlin",
        "moonbitstack/moonpgq/gremlin",
        "The text form of Gremlin: parse a traversal string into a plan, or run it "
        "against a graph.",
    ),
    (
        "cypher",
        "cypher",
        "moonbitstack/moonpgq/cypher",
        "openCypher parsing and execution: MATCH, OPTIONAL MATCH, WHERE, WITH, UNWIND, "
        "RETURN and the write clauses, plus pattern helpers.",
    ),
    (
        "gql",
        "gql",
        "moonbitstack/moonpgq/gql",
        "ISO/IEC 39075 GQL over the same engine: lower a GQL subset to openCypher or run "
        "it directly.",
    ),
    (
        "memory",
        "memory",
        "moonbitstack/moonpgq/memory",
        "An in-memory property graph backed by a moongraph topology, with labels, "
        "properties, meta-properties and multi-valued keys.",
    ),
    (
        "proj",
        "proj",
        "moonbitstack/moonpgq/proj",
        "Project any property graph into a moongraph topology to run PageRank, shortest "
        "paths and GraphSON export.",
    ),
    (
        "laws",
        "laws",
        "moonbitstack/moonpgq/laws",
        "Proof-carrying laws checked with moon prove over the graph invariants.",
    ),
    (
        "conformance",
        "conformance",
        "moonbitstack/moonpgq/conformance",
        "Replay suites for the vendored TinkerPop and openCypher feature files. The "
        "package carries tests only, so it publishes no items.",
    ),
]

TYPE_RE = re.compile(r"^pub(?:\((?:all|open)\))?\s+(enum|struct|suberror|trait)\s+(\w+)")
FN_RE = re.compile(r"^pub(?:\((?:all|open)\))?\s+fn\s+(?:\[[^\]]*\]\s+)?(\w+(?:::\w+)?)")
IMPL_RE = re.compile(r"^pub\s+impl\s+(.+?)\s+for\s+(\w+)")
SOURCE_DECL = re.compile(
    r"^\s*(?:pub(?:\((?:all|open)\))?\s+)?(?:fn|enum|struct|suberror|trait)\s+(?:\[[^\]]*\]\s+)?(\w+(?:::\w+)?)"
)


def source_files(folder):
    if folder == "":
        paths = sorted(SRC.glob("*.mbt"))
    elif folder == "conformance":
        paths = []
    else:
        paths = sorted((SRC / folder).glob("*.mbt"))
    for path in paths:
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        yield path


def docs_of(folder):
    """Map declaration keys to prose from `///` comments.

    Keys are `name` for free functions and types, `Type::method` for methods,
    `Type.member` for enum variants and struct fields, and `Trait::method`
    for trait members.
    """
    out = {}
    for path in source_files(folder):
        lines = path.read_text(encoding="utf-8").splitlines()
        pending = []
        owner = None
        depth = 0
        for raw in lines:
            line = raw.strip()
            if line == "///|":
                pending = []
                continue
            if line.startswith("///"):
                text = line[3:].strip()
                if text:
                    pending.append(text)
                continue
            if not line:
                pending = []
                continue
            if line.startswith("#"):
                continue
            impl_m = re.match(
                r"^\s*pub\s+impl\s+(.+?)\s+for\s+(\w+)\s+with\s+fn\s+(\w+)",
                raw,
            )
            if impl_m:
                if pending:
                    out[f"{impl_m.group(2)}::{impl_m.group(3)}"] = " ".join(pending)
                pending = []
                continue
            m = SOURCE_DECL.match(raw)
            if m and (raw.startswith(("pub", "fn ", "enum ", "struct ", "suberror ", "trait ")) or raw.startswith("  ") or raw.startswith("    ")) and not line.startswith(("return", "let", "if ", "for ", "while ", "match ", "guard ")):
                name = m.group(1)
                if owner and depth > 0 and "::" not in name:
                    key = f"{owner}::{name}"
                else:
                    key = name
                if pending:
                    out[key] = " ".join(pending)
                pending = []
                # Enter a type body when the declaration opens a brace.
                if re.search(r"\b(enum|struct|suberror|trait)\b", raw) and raw.rstrip().endswith("{"):
                    type_m = re.search(r"\b(?:enum|struct|suberror|trait)\s+(\w+)", raw)
                    if type_m:
                        owner = type_m.group(1)
                        depth = 1
                continue
            if owner and depth > 0:
                # Enum variants, error variants and struct fields.
                stripped = re.sub(r"//.*$", "", line).strip()
                if stripped.startswith("}"):
                    owner = None
                    depth = 0
                    pending = []
                    continue
                member = re.match(r"^([A-Za-z_]\w*)\b", stripped)
                if member and not stripped.startswith(("fn ", "pub ", "mut ")) or member and stripped.startswith("mut "):
                    key = f"{owner}.{member.group(1)}"
                    if pending and key not in out:
                        out[key] = " ".join(pending)
                    # Inline `//` comment on the same line as the member.
                    inline = re.search(r"//\s*(.+)$", line)
                    if inline and key not in out:
                        out[key] = inline.group(1).strip()
                pending = []
                continue
            pending = []
    return out


def parse_mbti(folder):
    path = (SRC / folder / "pkg.generated.mbti") if folder else (SRC / "pkg.generated.mbti")
    lines = path.read_text(encoding="utf-8").splitlines()
    items = []
    index = 0
    while index < len(lines):
        raw = lines[index]
        line = raw.strip()
        if not line.startswith("pub"):
            index += 1
            continue
        m = TYPE_RE.match(line)
        if m:
            kind, name = m.group(1), m.group(2)
            body = []
            if line.endswith("{"):
                index += 1
                while index < len(lines) and not lines[index].startswith("}"):
                    body.append(lines[index].strip())
                    index += 1
            public_body = kind == "trait" or line.startswith("pub(all)")
            shown = body if public_body else []
            sig = line.rstrip(" {") if shown else f"pub struct {name}"
            items.append({"kind": kind, "name": name, "sig": sig, "body": shown, "opaque": not public_body})
            index += 1
            continue
        m = FN_RE.match(line)
        if m:
            full = m.group(1)
            if "::" in full:
                owner, method = full.split("::", 1)
                items.append({"kind": "method", "name": method, "owner": owner, "sig": line})
            else:
                items.append({"kind": "fn", "name": full, "sig": line})
            index += 1
            continue
        m = IMPL_RE.match(line)
        if m:
            items.append({"kind": "impl", "name": m.group(1), "owner": m.group(2), "sig": line})
            index += 1
            continue
        index += 1
    return items


def prose(text):
    if not text:
        return ""
    escaped = html.escape(text, quote=False)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    return f"<p>{escaped}</p>"


def anchor(*parts):
    return "-".join(parts).replace("::", "-").replace(" ", "-").replace("_", "-").lower()


def entry_doc(docs, package, kind, owner, name):
    if kind in ("struct", "enum", "suberror", "trait", "fn"):
        return docs.get(name, "")
    if kind in ("method", "trait_method"):
        return docs.get(f"{owner}::{name}", "") or docs.get(f"{owner}.{name}", "")
    return ""


def sig_block(sig):
    return f'<pre class="sig"><code>{html.escape(sig, quote=False)}</code></pre>'


def member_list(type_name, kind, body, docs, package):
    if not body:
        return ""
    rows = []
    for line in body:
        line = line.strip()
        if not line or line.startswith("//"):
            continue
        if kind == "trait" and line.startswith("fn "):
            method = re.match(r"fn\s+(\w+)", line)
            if method:
                name = method.group(1)
                doc = docs.get(f"{type_name}.{name}", "") or docs.get(f"{type_name}::{name}", "")
                rows.append(
                    f'<li id="{anchor(package, type_name, name)}"><code class="member-sig">{html.escape(line)}</code>'
                    + (f"<small>{html.escape(doc)}</small>" if doc else "")
                    + "</li>"
                )
            continue
        m = re.match(r"^(\w+)\s*(.*)$", line)
        if not m:
            continue
        member = m.group(1)
        rest = m.group(2).strip()
        doc_key = f"{type_name}.{member}"
        doc = docs.get(doc_key, "")
        shown = line.rstrip(",")
        rows.append(
            "<li>"
            + f"<code>{html.escape(shown)}</code>"
            + (f"<small>{html.escape(doc)}</small>" if doc else "")
            + "</li>"
        )
    if not rows:
        return ""
    return f'<ul class="members">{"".join(rows)}</ul>'


def render():
    missing = []
    nav_parts = []
    body_parts = []
    total = 0
    package_count = 0
    seen_entries = 0

    for package, folder, route, intro in PACKAGES:
        package_count += 1
        items = parse_mbti(folder) if folder != "conformance" else []
        docs = docs_of(folder)
        types = [i for i in items if i["kind"] in ("enum", "struct", "suberror", "trait")]
        fns = [i for i in items if i["kind"] == "fn"]
        impls = [i for i in items if i["kind"] == "impl"]
        methods = [i for i in items if i["kind"] in ("method", "trait_method")]
        total += len([i for i in items if i["kind"] != "impl"])

        for item in types:
            if not entry_doc(docs, package, item["kind"], item["name"], item["name"]):
                missing.append(f"{package}: {item['kind']} {item['name']}")
        for item in fns:
            if not entry_doc(docs, package, "fn", "", item["name"]):
                missing.append(f"{package}: fn {item['name']}")
        for item in methods:
            if not entry_doc(docs, package, item["kind"], item["owner"], item["name"]):
                missing.append(f"{package}: method {item['owner']}::{item['name']}")
        for item in types:
            if item["body"] and not item.get("opaque"):
                for line in item["body"]:
                    stripped = line.strip()
                    if not stripped:
                        continue
                    if item["kind"] == "trait" and stripped.startswith("fn "):
                        continue
                    member = re.match(r"^(?:mut\s+)?(\w+)", stripped)
                    if member and f"{item['name']}.{member.group(1)}" not in docs:
                        missing.append(f"{package}: member {item['name']}.{member.group(1)}")

        pkg_anchor = anchor(package, "top")
        nav_parts.append(f'<li><a href="#{pkg_anchor}"><span class="nav-pkg">{package}</span><span class="nav-route">{route}</span></a><ol class="sub">')
        for item in sorted(types, key=lambda x: x["name"].lower()):
            nav_parts.append(f'<li><a href="#{anchor(package, item["name"])}">{item["name"]}</a></li>')
        if fns:
            nav_parts.append('<li class="nav-group">Functions</li>')
            for item in sorted(fns, key=lambda x: x["name"].lower()):
                nav_parts.append(f'<li><a href="#{anchor(package, item["name"])}">{item["name"]}</a></li>')
        nav_parts.append("</ol></li>")

        body_parts.append(f'<section class="api-package" id="{pkg_anchor}">')
        body_parts.append(
            f'<header class="package-head" data-index="{package_count:02d}"><span class="eyebrow">Package {package_count:02d} / {len(PACKAGES):02d}</span>'
            f'<h2>{package}</h2><p class="route"><code>{html.escape(route)}</code></p>'
            f"{prose(intro)}</header>"
        )
        if not items:
            body_parts.append('<p class="empty-package">No public items in this package.</p></section>')
            continue

        for item in sorted(types, key=lambda x: (x["kind"] == "trait", x["name"].lower())):
            name = item["name"]
            item_id = anchor(package, name)
            kind_label = {"suberror": "error"}.get(item["kind"], item["kind"])
            body_parts.append(f'<article class="api-entry api-type" id="{item_id}">')
            body_parts.append(
                f'<h3><span class="badge badge-{kind_label}">{kind_label}</span><span class="entry-name">{name}</span>'
                f'<a class="anchor-link" href="#{item_id}" aria-label="Link to {name}">#</a></h3>'
            )
            body_parts.append(prose(entry_doc(docs, package, item["kind"], name, name)))
            body_parts.append(sig_block(item["sig"] + (" {" if item["body"] else "")))
            members = member_list(name, item["kind"], item["body"], docs, package)
            if members:
                body_parts.append(members)
            own_methods = sorted([m for m in methods if m["owner"] == name], key=lambda x: x["name"].lower())
            if own_methods:
                body_parts.append('<div class="method-list">')
                for method in own_methods:
                    mid = anchor(package, name, method["name"])
                    body_parts.append('<div class="method-entry" id="' + mid + '">')
                    body_parts.append(
                        f'<h4><code>{name}::{html.escape(method["name"])}</code>'
                        f'<a class="anchor-link" href="#{mid}" aria-label="Link to {name}::{method["name"]}">#</a></h4>'
                    )
                    body_parts.append(prose(entry_doc(docs, package, "method", name, method["name"])))
                    body_parts.append(sig_block(method["sig"]))
                    body_parts.append("</div>")
                body_parts.append("</div>")
            own_impls = sorted({i["name"] for i in impls if i["owner"] == name})
            if own_impls:
                body_parts.append(
                    prose("Implements " + ", ".join(f"`{n}`" for n in own_impls) + ".")
                )
            body_parts.append("</article>")

        if fns:
            body_parts.append('<h3 class="group-title">Functions</h3>')
            for item in sorted(fns, key=lambda x: x["name"].lower()):
                name = item["name"]
                item_id = anchor(package, name)
                body_parts.append(f'<article class="api-entry api-fn" id="{item_id}">')
                body_parts.append(
                    f'<h4><span class="badge badge-fn">fn</span><span class="entry-name">{name}</span>'
                    f'<a class="anchor-link" href="#{item_id}" aria-label="Link to {name}">#</a></h4>'
                )
                body_parts.append(prose(entry_doc(docs, package, "fn", "", name)))
                body_parts.append(sig_block(item["sig"]))
                body_parts.append("</article>")

        body_parts.append("</section>")
        # Every public line in the interface must leave a trace.
        mbti_path = (SRC / folder / "pkg.generated.mbti") if folder else SRC / "pkg.generated.mbti"
        page_so_far = "\n".join(body_parts)
        for raw in mbti_path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line.startswith("pub"):
                continue
            m = TYPE_RE.match(line)
            if m:
                if f'id="{anchor(package, m.group(2))}"' not in page_so_far:
                    missing.append(f"{package}: entry dropped from page: {line}")
                continue
            m = FN_RE.match(line)
            if m:
                full = m.group(1)
                if "::" in full:
                    owner, method = full.split("::", 1)
                    if f'id="{anchor(package, owner, method)}"' not in page_so_far:
                        missing.append(f"{package}: method dropped from page: {line}")
                else:
                    if f'id="{anchor(package, full)}"' not in page_so_far:
                        missing.append(f"{package}: function dropped from page: {line}")
                continue
            m = IMPL_RE.match(line)
            if m and f'id="{anchor(package, m.group(2))}"' not in page_so_far:
                missing.append(f"{package}: impl owner missing from page: {line}")

    if missing:
        print("gen_api: missing documentation or page entries:", file=sys.stderr)
        for item in missing:
            print("  " + item, file=sys.stderr)
        raise SystemExit(1)

    template = (ROOT / "scripts" / "templates" / "api.html").read_text(encoding="utf-8")
    count = f"{package_count} packages · {total} public items"
    version = re.search(r'^version\s*=\s*"([^"]+)"', (ROOT / "moon.mod").read_text(encoding="utf-8"), re.M).group(1)
    page = (
        template.replace("<!-- nav -->", "\n".join(nav_parts))
        .replace("<!-- body -->", "\n".join(body_parts))
        .replace("<!-- count -->", count)
        .replace("<!-- version -->", version)
    )
    (DOCS / "api.html").write_text(page, encoding="utf-8", newline="\n")

    numbers = {
        "items": str(total),
        "version": version,
        "packages": str(package_count),
        "dialects": "3",
        "targets": "4",
    }
    for name in ("index.html", "guide.html", "showcase.html"):
        path = DOCS / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        filled = text
        for key, value in numbers.items():
            filled = re.sub(
                rf"(<!--\s*{key}\s*-->).*?(<!--\s*/\s*{key}\s*-->)",
                lambda m, v=value: m.group(1) + v + m.group(2),
                filled,
                flags=re.S,
            )
        if filled != text:
            path.write_text(filled, encoding="utf-8", newline="\n")
    print(f"docs: {package_count} packages, {total} public items, version {version}")


if __name__ == "__main__":
    render()
