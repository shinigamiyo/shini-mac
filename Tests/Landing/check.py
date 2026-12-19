"""Check static assets and package a private offline review copy. Uses Python 3 and node --check."""
import argparse
import plistlib
import json
from base64 import b64encode
from html import escape
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlparse
import re
import struct
import subprocess

root = Path(__file__).resolve().parents[2] / "Landing" / "public"
html = (root / "index.html").read_text()
css = (root / "style.css").read_text()
js = (root / "site.js").read_text()
production = "https://shini-mac.vercel.app/"
repository = "https://github.com/shinigamiyo/shini-mac"


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.targets = set()
        self.assets = set()
        self.sources = []
        self.tabs = []
        self.times = []
        self.time = False
        self.links = []
        self.downloads = []
        self.source = []

    def handle_starttag(self, tag, attrs):
        node = dict(attrs)
        if tag == "link" and node.get("rel") == "canonical":
            assert node["href"] == production
            return
        if "id" in node:
            assert node["id"] not in self.ids, node["id"]
            self.ids.add(node["id"])
        for attr in ("aria-controls", "aria-labelledby", "aria-describedby"):
            self.targets.update(node.get(attr, "").split())
        assert tag != "dialog"
        if tag == "a":
            classes = node.get("class", "").split()
            if "download" in classes:
                self.downloads.append(node["href"])
            if "repo" in classes:
                self.source.append(node["href"])
        if node.get("role") == "tab":
            self.tabs.append(node["aria-controls"])
        if tag == "time":
            self.time = True
        if "data-source" in node:
            self.sources.append(int(node["data-source"]))
        for key in ("href", "src"):
            if key not in node:
                continue
            url = node[key]
            if url.startswith("#"):
                self.targets.add(url[1:])
            elif urlparse(url).scheme or url.startswith("//"):
                assert tag == "a" and urlparse(url).scheme == "https"
                self.links.append(url)
            else:
                self.assets.add(url.lstrip("/"))

    def handle_data(self, data):
        if self.time:
            self.times.append(data)

    def handle_endtag(self, tag):
        if tag == "time":
            self.time = False


def check():
    config = json.loads((root.parent / "vercel.json").read_text())
    assert config["outputDirectory"] == "public"
    policy = {h["key"]: h["value"] for group in config["headers"] if group["source"] == "/(.*)" for h in group["headers"]}
    assert "microphone=()" in policy["Permissions-Policy"] and "connect-src 'none'" in policy["Content-Security-Policy"]
    assert f'<link rel="canonical" href="{production}">' in html
    assert f'<meta property="og:url" content="{production}">' in html
    assert f'<meta property="og:image" content="{production}cover.png">' in html
    page = Page()
    page.feed(html)
    assert not page.targets - page.ids, page.targets - page.ids
    assert page.times == ["00:00", "00:03", "00:09", "00:15"]
    assert page.tabs == ["talk", "summary", "chat"]
    assert page.sources[:2] == [1, 2] and all(0 <= i < len(page.times) for i in page.sources)
    version = plistlib.loads((root.parents[1] / "Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
    image = f"{repository}/releases/download/v{version}/Shini-{version}-arm64.dmg"
    assert page.downloads == [image, image] and page.source == [repository]
    assert set(page.links) == {image, repository, repository + "#build",
                               f"{repository}/releases/tag/v{version}",
                               "https://bolshakov-ai.vercel.app/", "https://bolshakov-ai.vercel.app/cases/shini-mac"}
    assert "Разработал Владимир Большаков" in html and "Как я сделал Shini" in html
    assert "ранний доступ" not in html.lower() and "showModal" not in js
    assert "без Apple Developer ID" in html and "macOS 15+" in html and "Apple Silicon" in html
    page.assets.update(re.findall(r"url\(([^)]+)\)", css))
    for asset in page.assets:
        path = (root / asset).resolve()
        assert root in path.parents and path.is_file(), asset
    expected = page.assets | {"index.html", "cover.png", "fonts/onest-OFL.txt", "fonts/caveat-OFL.txt"}
    actual = {f.relative_to(root).as_posix() for f in root.rglob("*") if f.is_file()}
    assert actual == expected, actual ^ expected
    assert struct.unpack(">2I", (root / "cover.png").read_bytes()[16:24]) == (1200, 630)
    assert "prefers-reduced-motion" in css and "prefers-reduced-motion" in js
    subprocess.run(["node", "--check", str(root / "site.js")], check=True)
    print("OK: 3 tabs, 4 cues, sources, links, motion, script and", len(expected), "public files")


def embed(file):
    media = "font/woff2" if file.endswith("woff2") else "image/svg+xml"
    return "data:" + media + ";base64," + b64encode((root / file).read_bytes()).decode()


def package(output):
    styles = re.sub(r"url\(([^)]+)\)", lambda x: "url(" + embed(x[1]) + ")", css)
    doc = re.sub(r'  <link rel="(?:preload|canonical)".*\n|  <meta property="og:(?:image|url).*\n', "", html)
    doc = re.sub(r'(src|href)="/?shini.svg"', lambda x: x[1] + '="' + embed("shini.svg") + '"', doc)
    doc = doc.replace('<link rel="stylesheet" href="/style.css">', '<style>' + styles + '</style>')
    doc = doc.replace('<script defer src="/site.js"></script>', '')
    doc = doc.replace('</body>', '<script>' + js + '</script>\n</body>')
    for license in sorted((root / "fonts").glob("*-OFL.txt")):
        doc = doc.replace("</body>", '<template class="font-license">' + escape(license.read_text()) + "</template>\n</body>")
    assert not re.search(r'(src|href)="(?!data:|#|https://)|url\((?!data:|#)', doc)
    assert root not in output.resolve().parents
    output.write_text(doc)
    print("Wrote standalone HTML with inline SVG, fonts, licenses and playback controls")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--offline", type=Path)
    args = cli.parse_args()
    check()
    if args.offline:
        package(args.offline)
