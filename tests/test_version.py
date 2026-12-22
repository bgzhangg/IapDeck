import pathlib
import plistlib
import re
import xml.etree.ElementTree as ET

from iapdeck import __version__

ROOT = pathlib.Path(__file__).resolve().parents[1]


def test_same_version_everywhere():
    meson = re.search(r"version: '([\d.]+)'", (ROOT / "meson.build").read_text())[1]
    metainfo = ET.parse(ROOT / "data/io.github.bgzhangg.IapDeck.metainfo.xml").find("releases/release")
    assert meson == __version__
    assert metainfo.get("version") == __version__
    plist = ROOT / "macos/Support/Info.plist"
    if plist.exists():  # el Flatpak se compila sin la carpeta de macOS
        assert plistlib.loads(plist.read_bytes())["CFBundleShortVersionString"] == __version__
