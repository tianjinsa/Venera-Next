"""Check the short branch indexes without fetching GitHub or loading Flutter."""

from collections import Counter
from pathlib import Path
import re
import unittest
from urllib.parse import unquote


ROOT = Path(__file__).resolve().parents[3]
AGENT = ROOT / "doc/agent"
REGISTER = AGENT / "branch-change-register.md"
MIGRATION = AGENT / "migration.md"
HISTORY = AGENT / "history"


def text(path):
    return path.read_text(encoding="utf-8")


def links(page):
    for link in re.findall(r"\]\(([^()\s]+)\)", text(page)):
        if ":" not in link:
            path, _, fragment = unquote(link).partition("#")
            yield (page.parent / path).resolve() if path else page, fragment


def headings(page):
    # Only plain Markdown headings and explicit bookmarks used in these docs.
    source = text(page)
    anchors = set(re.findall(r'<a (?:name|id)="([^"]+)"', source))
    for title in re.findall(r"^#{1,6} (.+)$", source, re.MULTILINE):
        anchors.add(re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-"))
    return anchors


class AgentDocsTests(unittest.TestCase):
    def test_current_ids_are_unique_and_match_index_ranges(self):
        expected = set()
        for prefix, first, last in re.findall(r"([A-Z])(\d+)–\1(\d+)", text(REGISTER)):
            expected.update(f"{prefix}{i:02}" for i in range(int(first), int(last) + 1))
        # Original identifiers stay addressable even after an upstream replacement.
        for prefix, first, last in [("A", 1, 16), ("O", 1, 10), ("R", 0, 12),
                                    ("C", 1, 6), ("M", 1, 2)]:
            for i in range(first, last + 1):
                self.assertIn(f"{prefix}{i:02}", expected)
        targets = {path for path, _ in links(REGISTER)}
        entries = Counter()
        for table in (AGENT / "register").glob("*.md"):
            self.assertIn(table, targets)
            entries.update(re.findall(r"^\|\s*([A-Z]\d+)\s*\|", text(table), re.MULTILINE))
        self.assertEqual(entries, Counter(expected))

    def test_each_record_is_listed_once_in_its_month(self):
        months = {path for path, _ in links(MIGRATION)}
        for folder in HISTORY.iterdir():
            if folder.is_dir():
                listing = folder / "README.md"
                self.assertIn(listing, months)
                listed = Counter(path for path, _ in links(listing))
                for record in folder.glob("*.md"):
                    if record != listing:
                        self.assertEqual(listed[record], 1, record)

    def test_local_links_and_section_targets(self):
        pages = [REGISTER, MIGRATION, ROOT / "agent.md", ROOT / "AGENTS.md",
                 *ROOT.glob(".agents/skills/venera-*/SKILL.md"),
                 *(AGENT / "register").glob("*.md"), *HISTORY.rglob("*.md")]
        for page in pages:
            for path, fragment in links(page):
                with self.subTest(page=page.relative_to(ROOT), link=path, section=fragment):
                    self.assertTrue(path.is_file())
                    if fragment:
                        self.assertIn(fragment, headings(path))


if __name__ == "__main__":
    unittest.main()
