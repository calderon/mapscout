"""The API page of MapScout's site (#657): https://calderon.github.io/mapscout/api/
made from API.md, so the API is written once. API.md has an English and a
Spanish half ("## English", "## Español"); each becomes a section of the page,
with a table of contents of its "###" headings, in the home page's look
(api_template.html). Never edit docs/api/index.html by hand:

    python3 dev/tools/site/api_page.py          # writes docs/api/index.html
    python3 dev/tools/site/api_page.py --check  # fails when it isn't up to date (CI)

Only the Markdown API.md uses is understood: headings, paragraphs, tables,
fenced code blocks, lists, `code`, **bold**, *italics* and [links](url).
Python's standard library only.
"""

import html
import os
import re
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
SOURCE = os.path.join(ROOT, "API.md")
TEMPLATE = os.path.join(HERE, "api_template.html")
OUT = os.path.join(ROOT, "docs", "api", "index.html")

LANGUAGES = (("en", "## English"), ("es", "## Español"))


def slug(text):
    """"Lighting up a result" -> "lighting-up-a-result" (accents dropped)"""
    plain = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
    plain = re.sub(r"`|\*", "", plain).lower()
    return re.sub(r"[^a-z0-9]+", "-", plain).strip("-")


def inline(text):
    """A line's inline Markdown as HTML: code first (nothing inside it is
    Markdown), then links, bold and italics; everything else escaped"""
    codes = []

    def keep_code(match):
        codes.append("<code>%s</code>" % html.escape(match.group(1), quote=False))
        return "\x00%d\x00" % (len(codes) - 1)

    text = re.sub(r"`([^`]+)`", keep_code, text)
    text = html.escape(text, quote=False)
    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)",
                  lambda m: '<a href="%s">%s</a>' % (html.escape(m.group(2)), m.group(1)), text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", r"<em>\1</em>", text)
    return re.sub("\x00(\\d+)\x00", lambda m: codes[int(m.group(1))], text)


def _cells(line):
    """A table row's cells: split on "|" outside `code`"""
    cells, current, in_code = [], "", False
    for char in line.strip().strip("|"):
        if char == "`":
            in_code = not in_code
        if char == "|" and not in_code:
            cells.append(current.strip())
            current = ""
        else:
            current += char
    cells.append(current.strip())
    return cells


def blocks(markdown, prefix):
    """(HTML of a Markdown text, [(id, title)] of its "###" headings);
    heading ids start with prefix ("en-")"""
    lines = markdown.replace("\r\n", "\n").split("\n")
    out, toc, i = [], [], 0
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        if line.startswith("```"):
            language = line[3:].strip()
            code = []
            i += 1
            while i < len(lines) and not lines[i].startswith("```"):
                code.append(lines[i])
                i += 1
            i += 1
            cls = ' class="language-%s"' % html.escape(language) if language else ""
            out.append('<pre><code%s>%s</code></pre>' % (cls, html.escape("\n".join(code), quote=False)))
            continue
        heading = re.match(r"(#{1,6})\s+(.*)", line)
        if heading:
            level, title = len(heading.group(1)), heading.group(2).strip()
            anchor = prefix + slug(title)
            if level == 3:
                toc.append((anchor, re.sub(r"`|\*", "", title)))
            out.append('<h%d id="%s">%s</h%d>' % (level, anchor, inline(title), level))
            i += 1
            continue
        if line.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(_cells(lines[i]))
                i += 1
            head, body = rows[0], [r for r in rows[1:] if not all(re.fullmatch(r":?-+:?", c) for c in r)]
            table = ['<div class="table"><table>', "<thead><tr>"]
            table += ["<th>%s</th>" % inline(c) for c in head]
            table.append("</tr></thead><tbody>")
            for row in body:
                table.append("<tr>" + "".join("<td>%s</td>" % inline(c) for c in row) + "</tr>")
            table.append("</tbody></table></div>")
            out.append("".join(table))
            continue
        if re.match(r"([-*]|\d+\.)\s", line):
            ordered = bool(re.match(r"\d+\.", line))
            items = []
            while i < len(lines) and re.match(r"([-*]|\d+\.)\s", lines[i]):
                items.append("<li>%s</li>" % inline(re.sub(r"^([-*]|\d+\.)\s+", "", lines[i])))
                i += 1
            tag = "ol" if ordered else "ul"
            out.append("<%s>%s</%s>" % (tag, "".join(items), tag))
            continue
        paragraph = []
        while (i < len(lines) and lines[i].strip() and not lines[i].startswith(("```", "|", "#"))
               and not re.match(r"([-*]|\d+\.)\s", lines[i])):
            paragraph.append(lines[i].strip())
            i += 1
        out.append("<p>%s</p>" % inline(" ".join(paragraph)))
    return "\n".join(out), toc


def halves(markdown):
    """{"en": text, "es": text}: API.md's two halves, without their headings"""
    found, starts = {}, []
    for language, heading in LANGUAGES:
        match = re.search(r"^%s\s*$" % re.escape(heading), markdown, re.M)
        if not match:
            raise ValueError("API.md has no %r heading" % heading)
        starts.append((match.start(), match.end(), language))
    starts.sort()
    for n, (_, end, language) in enumerate(starts):
        stop = starts[n + 1][0] if n + 1 < len(starts) else len(markdown)
        found[language] = markdown[end:stop].strip()
    return found


def toc_html(toc):
    return "\n".join('<li><a href="#%s">%s</a></li>' % (anchor, html.escape(title)) for anchor, title in toc)


def build(markdown, template):
    """The page's HTML from API.md's text and the template"""
    page = template
    for language, text in halves(markdown).items():
        body, toc = blocks(text, language + "-")
        page = page.replace("{{%s_BODY}}" % language.upper(), body).replace("{{%s_TOC}}" % language.upper(),
                                                                            toc_html(toc))
    return page


def main(argv):
    with open(SOURCE, encoding="utf-8") as source, open(TEMPLATE, encoding="utf-8") as template:
        page = build(source.read(), template.read())
    if "--check" in argv:
        current = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        if current != page:
            sys.exit("docs/api/index.html is not up to date with API.md: run python3 dev/tools/site/api_page.py")
        print("docs/api/index.html is up to date")
        return
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as out:
        out.write(page)
    print("docs/api/index.html written")


if __name__ == "__main__":
    main(sys.argv[1:])
