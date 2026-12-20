# SPDX-License-Identifier: MPL-2.0
"""Check the sample tour and the exact set of files intended for GitHub Pages."""
from html.parser import HTMLParser
from pathlib import Path
import re
import struct
import unittest
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[2]
SITE = ROOT / "site" / "public"
SIZES = {"mac": (1310, 845), "iphone": (1206, 2622), "ipad": (1640, 2360)}


class Tour(HTMLParser):
    def __init__(self):
        super().__init__()
        self.choices = []
        self.targets = set()
        self.links = []
        self.videos = []
        self.qualities = []
        self.captions = []
        self.feed((SITE / "index.html").read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "option":
            self.choices.append(attrs["value"])
        if tag == "video":
            self.videos.append(attrs)
        if "data-quality" in attrs:
            self.qualities.append(attrs["data-quality"])
        if tag == "track" and attrs.get("kind") == "captions":
            self.captions.append((attrs["srclang"], attrs["src"]))
        if "id" in attrs:
            self.targets.add("#" + attrs["id"])
        for key in ["href", "src", "data-quality"]:
            if key in attrs:
                self.links.append(attrs[key])


class MarketingSite(unittest.TestCase):
    def test_screen_matrix(self):
        # Name the screenshots after the app's actual Page cases.
        native = (ROOT / "app/Sources/App/Budget.swift").read_text(encoding="utf-8")
        pages = native.split("enum Page:", 1)[1].split("var everyday:", 1)[0]
        names = re.findall(r'case \w+ = "([^"]+)"', pages)
        slugs = [name.lower().replace(" ", "-") for name in names]
        self.assertEqual(Tour().choices, slugs + ["welcome", "today-dark"])
        gallery = (ROOT / "docs/screenshots.md").read_text(encoding="utf-8")
        for platform, size in SIZES.items():
            seen = set()
            for path in (SITE / "screens" / platform).glob("*.png"):
                self.assertIn("../" + path.relative_to(ROOT).as_posix(), gallery)
                png = path.read_bytes()
                self.assertTrue(png.startswith(b"\x89PNG\r\n\x1a\n"), path)
                self.assertEqual(struct.unpack(">II", png[16:24]), size, path)
                self.assertNotIn(hash(png), seen, f"Duplicate capture at {path}")
                seen.add(hash(png))

    def test_public_files(self):
        # An unexpected file should prompt review before the site is published.
        files = {
            ".nojekyll", "CNAME", "index.html", "app.js", "styles.css",
            "assets/coast.svg", "assets/mark.svg", "assets/puffin.svg",
            "assets/fonts/fraunces-latin-standard-italic.woff2",
            "assets/fonts/fraunces-latin-standard-normal.woff2",
            "assets/fonts/OFL.txt", "screens/ipad/simplefin.png",
            "screens/iphone/activity-posted.png", "screens/iphone/receipt.png",
            "screens/iphone/receipt-preview.png",
            "media/paper-coast.mp4", "media/paper-coast-4k.mp4", "media/paper-coast.vtt",
        }
        self.assertEqual((SITE / "CNAME").read_text().strip(), "budgetpuffin.com")
        tour = Tour()
        for platform in SIZES:
            files.update(f"screens/{platform}/{slug}.png" for slug in tour.choices)
        paths = list(SITE.rglob("*"))
        self.assertFalse(any(path.is_symlink() for path in paths))
        self.assertEqual(files, {p.relative_to(SITE).as_posix() for p in paths if p.is_file()})
        project = "https://github.com/andrewkirc/BudgetPuffin"
        self.assertIn(project, tour.links)
        for url in tour.links:
            self.assertIn(url, files | tour.targets | {project})
        for url in re.findall(r'url\("([^"]+)"\)', (SITE / "styles.css").read_text()):
            self.assertIn(url, files)

    def test_paper_coast(self):
        tour = Tour()
        video, = tour.videos
        self.assertIn("controls", video)
        self.assertIn("playsinline", video)
        self.assertNotIn("autoplay", video)
        self.assertNotIn("src", video)
        self.assertEqual(video.get("preload"), "none")
        self.assertEqual(tour.qualities, ["media/paper-coast.mp4", "media/paper-coast-4k.mp4"])
        self.assertEqual(tour.captions, [("en", "media/paper-coast.vtt")])
        self.assertTrue((SITE / tour.captions[0][1]).read_text().startswith("WEBVTT"))
        hd, uhd = [SITE / name for name in tour.qualities]
        self.assertLess(hd.stat().st_size, 10_000_000)
        self.assertLess(hd.stat().st_size, uhd.stat().st_size)
        for movie in (hd, uhd):
            # Fast-start MP4 puts the movie metadata before the media payload.
            with movie.open("rb") as stream:
                header = stream.read(64 * 1024)
            self.assertEqual(header[4:8], b"ftyp")
            self.assertGreater(header.find(b"moov"), 0)
            self.assertNotIn(b"mdat", header.split(b"moov", 1)[0])

    def test_documentation_links(self):
        docs = [ROOT / "README.md", ROOT / "LICENSING.md", *sorted((ROOT / "docs").rglob("*.md"))]
        for doc in docs:
            text = doc.read_text(encoding="utf-8")
            for link in re.findall(r'(?:\]\(|(?:href|src)=")([^)"]+)', text):
                if not link.startswith(("https://", "#")):
                    path = unquote(link.split("#")[0])
                    self.assertTrue((doc.parent / path).exists(), f"{doc.relative_to(ROOT)}: {link}")


if __name__ == "__main__":
    unittest.main()
