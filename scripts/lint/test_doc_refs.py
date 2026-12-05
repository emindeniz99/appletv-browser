"""Tests for doc-refs.py: docs/install-with-an-agent.md is followed by an agent on someone else's
Mac, so a task, script or heading renamed under it must fail lint here, while placeholders, files
the doc tells you to create (gitignored) and code that only looks like a heading must not."""

import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("doc_refs", pathlib.Path(__file__).with_name("doc-refs.py"))
doc_refs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(doc_refs)

MISE = '[tasks."build:distribution"]\nrun = "true"\n[tasks.blocklists]\nrun = "true"\n'


def checkout(doc: str, files: dict[str, str] | None = None) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    all_files = {
        "mise.toml": MISE,
        ".gitignore": "Config/Local.xcconfig\nnode_modules/\n",
        "Config/Local.xcconfig.example": "",
        "scripts/bundle-id.sh": "",
        "README.md": "# Web Browser\n\n## Install\n\n### A free Apple account\n",
        "docs/guide.md": doc,
        **(files or {}),
    }
    for name, text in all_files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


def findings(doc: str, files: dict[str, str] | None = None) -> list[str]:
    return doc_refs.findings(checkout(doc, files), ("docs/guide.md",))


class DocRefsTests(unittest.TestCase):
    def test_this_repository_passes(self):
        self.assertEqual(doc_refs.findings(doc_refs.ROOT), [])

    def test_the_agent_doc_is_checked_and_the_readme_links_to_it(self):
        # The README's prompt sends an agent to this file: losing it, or the link, strands every
        # install that starts from the README.
        self.assertIn("docs/install-with-an-agent.md", doc_refs.DOCS)
        self.assertIn("docs/install-with-an-agent.md", (doc_refs.ROOT / "README.md").read_text())

    def test_a_task_mise_toml_does_not_define_is_a_finding(self):
        doc = "Run `mise run blocklists`, then:\n\n```bash\nmise run build:dist -- --device <udid>\n```\n"
        self.assertEqual(findings(doc), ["docs/guide.md:4: mise run build:dist: no such task in mise.toml"])

    def test_a_renamed_script_is_a_finding_and_an_ignored_file_is_not(self):
        # Config/Local.xcconfig is the file the doc tells you to make; git ignores it, so no
        # checkout has it. scripts/node_modules is an ignored folder.
        doc = (
            '```bash\ncp Config/Local.xcconfig.example Config/Local.xcconfig\n"$(scripts/bundle-id.sh)"\n```\n'
            "Then `scripts/bundle_id.sh` and `scripts/node_modules/`.\n"
        )
        self.assertEqual(findings(doc), ["docs/guide.md:5: scripts/bundle_id.sh: not in the repository"])

    def test_placeholders_globs_and_paths_outside_the_repository_are_skipped(self):
        doc = "`<path/to/Browser.app>`, `scripts/*.sh`, `Library/Caches/Diagnostics/`, `Browser`\n"
        self.assertEqual(findings(doc), [])

    def test_a_link_to_a_missing_heading_or_file_is_a_finding(self):
        doc = (
            "[ok](../README.md#a-free-apple-account) [gone](../README.md#names) "
            "[file](missing.md) [web](https://example.com/x#y)\n"
        )
        self.assertEqual(
            findings(doc),
            [
                "docs/guide.md:1: ../README.md#names: no such heading in README.md",
                "docs/guide.md:1: missing.md: no such file",
            ],
        )

    def test_a_comment_in_a_code_block_is_not_a_heading(self):
        # `# install the Release build` inside a fence is a shell comment; GitHub makes no anchor.
        doc = "```bash\n# build\n```\n\n## Build\n\n[here](#build) [there](#build-1)\n"
        self.assertEqual(findings(doc), ["docs/guide.md:7: #build-1: no such heading in docs/guide.md"])

    def test_repeated_headings_get_numbered_anchors(self):
        doc = "## Steps\n\n## Steps\n\n[second](#steps-1)\n"
        self.assertEqual(findings(doc), [])


if __name__ == "__main__":
    unittest.main()
