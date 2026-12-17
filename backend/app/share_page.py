"""The page a share link opens: a study guide as plain, self-contained HTML.

It's rendered on the server with its styles inline and no scripts, so it needs
nothing else from the app. That way a Cloudflare Access rule only has to let
/share through, and nothing about the account or the rest of the app is exposed.
"""
from __future__ import annotations

import html
import re

_SAFE_URL = re.compile(r"^(https?://|mailto:)", re.I)

_INLINE = [
    # [L3 12:34] or [L3]: a lecture citation. Shown as text (the audio isn't shared).
    ("cite", re.compile(r"\[L(\d+)(?:\s+(\d{1,2}:\d{2}(?::\d{2})?))?\](?!\()")),
    ("time", re.compile(r"\[(\d{1,2}:\d{2}(?::\d{2})?)\](?!\()")),
    ("code", re.compile(r"`([^`]+)`")),
    ("link", re.compile(r"\[([^\]]+)\]\(([^)\s]+)\)")),
    ("bold", re.compile(r"\*\*([^*]+)\*\*")),
    ("strike", re.compile(r"~~([^~]+)~~")),
    ("em", re.compile(r"(?<![*\w])\*([^*\n]+)\*(?!\*)")),
    ("em", re.compile(r"(?<![\w(])_([^_\n]+)_(?!\w)")),
    ("url", re.compile(r"(https?://[^\s<)]+[^\s<).,;:!?])")),
]


def inline(text: str, lectures: dict | None = None) -> str:
    out, rest = [], text
    while rest:
        best = None
        for kind, rx in _INLINE:
            m = rx.search(rest)
            if m and (best is None or m.start() < best[1].start()):
                best = (kind, m)
        if not best:
            out.append(html.escape(rest))
            break
        kind, m = best
        out.append(html.escape(rest[:m.start()]))
        if kind == "cite":
            name = (lectures or {}).get(f"L{m.group(1)}") or f"Lecture {m.group(1)}"
            label = name + (f", {m.group(2)}" if m.group(2) else "")
            out.append(f'<span class="cite">{html.escape(label)}</span>')
        elif kind == "time":
            out.append(f'<span class="cite">{html.escape(m.group(1))}</span>')
        elif kind == "code":
            out.append(f"<code>{html.escape(m.group(1))}</code>")
        elif kind == "link":
            if _SAFE_URL.match(m.group(2)):
                out.append(f'<a href="{html.escape(m.group(2), quote=True)}" rel="noopener noreferrer nofollow">{inline(m.group(1), lectures)}</a>')
            else:
                out.append(inline(m.group(1), lectures))
        elif kind == "url":
            out.append(f'<a href="{html.escape(m.group(1), quote=True)}" rel="noopener noreferrer nofollow">{html.escape(m.group(1))}</a>')
        else:
            tag = {"bold": "strong", "strike": "s", "em": "em"}[kind]
            out.append(f"<{tag}>{inline(m.group(1), lectures)}</{tag}>")
        rest = rest[m.end():]
    return "".join(out)


def markdown_to_html(source: str, lectures: dict | None = None) -> str:
    """lectures: {"L1": "Lecture 5"} names for citations like [L1 12:34]."""
    blocks: list[str] = []
    para: list[str] = []
    items: list[str] = []
    ordered = False

    def flush_para():
        if para:
            blocks.append("<p>" + "<br>".join(inline(line, lectures) for line in para) + "</p>")
            para.clear()

    def flush_list():
        if items:
            tag = "ol" if ordered else "ul"
            blocks.append(f"<{tag}>" + "".join(f"<li>{inline(i, lectures)}</li>" for i in items) + f"</{tag}>")
            items.clear()

    for line in (source or "").replace("\r\n", "\n").split("\n"):
        bullet = re.match(r"^\s*[-*]\s+(.*)$", line)
        numbered = re.match(r"^\s*\d+[.)]\s+(.*)$", line)
        heading = re.match(r"^(#{1,4})\s+(.*)$", line)
        if bullet or numbered:
            flush_para()
            if items and ordered != bool(numbered):
                flush_list()
            ordered = bool(numbered)
            items.append((bullet or numbered).group(1))
        elif heading:
            flush_para()
            flush_list()
            level = min(len(heading.group(1)) + 1, 4)
            blocks.append(f"<h{level}>{inline(heading.group(2), lectures)}</h{level}>")
        elif not line.strip():
            flush_para()
            flush_list()
        else:
            flush_list()
            para.append(line)
    flush_para()
    flush_list()
    return "\n".join(blocks)


_STYLE = """
:root{color-scheme:light dark;--ink:#2b2622;--soft:#6f665e;--line:#e7dfd6;--paper:#fffdf9;--wash:#f6f1ea;--accent:#8a5a44}
@media (prefers-color-scheme:dark){:root{--ink:#eee7df;--soft:#b3a99f;--line:#3a332d;--paper:#1d1a17;--wash:#26221e;--accent:#d9a283}}
*{box-sizing:border-box}
body{margin:0;background:var(--wash);color:var(--ink);font:16px/1.65 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
main{max-width:46rem;margin:0 auto;padding:2.5rem 1.25rem 4rem}
.card{background:var(--paper);border:1px solid var(--line);border-radius:18px;padding:2rem 2rem 2.25rem}
.eyebrow{font-size:.78rem;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:var(--accent)}
h1{font-family:Georgia,"Times New Roman",serif;font-weight:600;font-size:2rem;line-height:1.2;margin:.3rem 0 .4rem}
.meta{color:var(--soft);font-size:.9rem;margin-bottom:1.5rem;padding-bottom:1.25rem;border-bottom:1px solid var(--line)}
h2,h3,h4{font-family:Georgia,"Times New Roman",serif;font-weight:600;line-height:1.3;margin:1.6rem 0 .5rem}
h2{font-size:1.45rem}h3{font-size:1.2rem}h4{font-size:1.05rem}
ul,ol{padding-left:1.4rem}li{margin:.25rem 0}
code{background:var(--wash);border-radius:5px;padding:.1rem .35rem;font-size:.88em}
a{color:var(--accent)}
.cite{display:inline-block;background:var(--wash);color:var(--soft);border-radius:6px;padding:0 .35rem;font-size:.8em;font-weight:600;white-space:nowrap}
footer{color:var(--soft);font-size:.8rem;text-align:center;margin-top:1.5rem}
@media (max-width:600px){main{padding:1rem .75rem 3rem}.card{padding:1.4rem 1.25rem 1.6rem;border-radius:14px}h1{font-size:1.65rem}}
@media print{body{background:#fff}.card{border:0;padding:0}footer{display:none}}
"""


def page(title: str, eyebrow: str, meta: str, body_md: str, lectures: dict | None = None) -> str:
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<meta name="referrer" content="no-referrer">
<title>{html.escape(title)}</title>
<style>{_STYLE}</style>
</head>
<body>
<main>
<article class="card">
<div class="eyebrow">{html.escape(eyebrow)}</div>
<h1>{html.escape(title)}</h1>
<div class="meta">{html.escape(meta)}</div>
{markdown_to_html(body_md, lectures)}
</article>
<footer>Shared from CourseLoad · read only</footer>
</main>
</body>
</html>"""


def gone() -> str:
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow"><title>Link not available</title><style>{_STYLE}</style></head>
<body><main><article class="card"><h1>This link isn't available</h1>
<p>It may have been turned off or expired. Ask the person who shared it for a new one.</p></article></main></body></html>"""
