"""Tests for api_page.py (#657): the API page made from API.md"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api_page  # noqa: E402

SAMPLE = """# MapScout API

[English](#english) · [Español](#español)

## English

Other addons use `MapScoutAPI`. **Check** it *exists*.

### Lighting up a result

| Function | What it does |
|---|---|
| `MapScoutAPI:Show(a \\| b)` | Shows <it> & [more](https://example.com) |

#### Places of areas

- one
- two

```lua
local x = 1 < 2
```

## Español

### Iluminar un resultado

Texto en español.
"""

TEMPLATE = "{{EN_TOC}}|{{EN_BODY}}|{{ES_TOC}}|{{ES_BODY}}"


class ApiPage(unittest.TestCase):
    def setUp(self):
        self.page = api_page.build(SAMPLE, TEMPLATE)

    def test_each_language_is_its_own_section_with_its_contents(self):
        en_toc, rest = self.page.split("|", 1)
        self.assertEqual('<li><a href="#en-lighting-up-a-result">Lighting up a result</a></li>', en_toc)
        self.assertIn('<li><a href="#es-iluminar-un-resultado">Iluminar un resultado</a></li>', rest)
        self.assertNotIn("Español</a>", rest)  # the line linking the halves is left out
        self.assertNotIn("<h2", rest)  # and their headings

    def test_inline_markdown_and_escaping(self):
        self.assertIn("<p>Other addons use <code>MapScoutAPI</code>. <strong>Check</strong> it <em>exists</em>.</p>",
                      self.page)
        self.assertIn('Shows &lt;it&gt; &amp; <a href="https://example.com">more</a>', self.page)
        self.assertIn("<code>MapScoutAPI:Show(a \\| b)</code>", self.page)  # a | inside code is not a cell

    def test_tables_lists_headings_and_code(self):
        self.assertIn("<thead><tr><th>Function</th><th>What it does</th></tr></thead>", self.page)
        self.assertEqual(1, self.page.count("<tr><td>"))  # the separator row is not a row
        self.assertIn("<ul><li>one</li><li>two</li></ul>", self.page)
        self.assertIn('<h4 id="en-places-of-areas">', self.page)
        self.assertIn('<pre><code class="language-lua">local x = 1 &lt; 2</code></pre>', self.page)

    def test_slugs_drop_accents_and_marks(self):
        self.assertEqual("anadir-a-los-proveedores-de-mapscout", api_page.slug("Añadir a los proveedores de MapScout"))
        self.assertEqual("lighting-up-a-result", api_page.slug("Lighting up a `result`"))

    def test_api_md_needs_both_halves(self):
        with self.assertRaises(ValueError):
            api_page.build("# API\n\n## English\n\nOnly English.", TEMPLATE)

    def test_the_published_page_is_up_to_date_with_api_md(self):
        with open(api_page.SOURCE, encoding="utf-8") as source, open(api_page.TEMPLATE, encoding="utf-8") as template:
            expected = api_page.build(source.read(), template.read())
        with open(api_page.OUT, encoding="utf-8") as page:
            self.assertEqual(expected, page.read(), "run python3 dev/tools/site/api_page.py")


if __name__ == "__main__":
    unittest.main()
