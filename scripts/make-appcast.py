"""Create Sparkle's release feed for an archive already signed by sign_update."""
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path
from urllib.parse import quote
import argparse
import base64
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)

parser = argparse.ArgumentParser()
parser.add_argument("archive", type=Path)
parser.add_argument("info", type=Path)
parser.add_argument("repository")
parser.add_argument("tag")
parser.add_argument("output", type=Path)
args = parser.parse_args()
metadata = plistlib.loads(args.info.read_bytes())
version = metadata["CFBundleShortVersionString"]
build = metadata["CFBundleVersion"]
if args.tag != "v" + version or not re.fullmatch(r"[0-9]+", build):
    sys.exit("App bundle version and release tag disagree.")
if not re.fullmatch(r"[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+", args.repository):
    sys.exit("Invalid repository.")
signed = sys.stdin.read()
signature = re.search(r'sparkle:edSignature="([a-zA-Z0-9+/=]+)"', signed)
length = re.search(r'length="([0-9]+)"', signed)
if not signature or not length or len(base64.b64decode(signature[1], validate=True)) != 64:
    sys.exit("sign_update produced an invalid EdDSA signature.")
if int(length[1]) != args.archive.stat().st_size:
    sys.exit("Archive size changed after Sparkle signing.")

repo = "https://github.com/" + args.repository
release = repo + "/releases/tag/" + quote(args.tag)
download = repo + "/releases/download/" + quote(args.tag) + "/" + quote(args.archive.name)
root = ET.Element("rss", {"version": "2.0"})
channel = ET.SubElement(root, "channel")
ET.SubElement(channel, "title").text = "声屿"
ET.SubElement(channel, "link").text = repo
ET.SubElement(channel, "description").text = "声屿 macOS 更新"
ET.SubElement(channel, "language").text = "zh-CN"
item = ET.SubElement(channel, "item")
ET.SubElement(item, "title").text = "声屿 " + version
ET.SubElement(item, "link").text = release
ET.SubElement(item, "pubDate").text = format_datetime(datetime.now(timezone.utc), usegmt=True)
ET.SubElement(item, f"{{{SPARKLE}}}version").text = build
ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = version
ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = metadata["LSMinimumSystemVersion"]
ET.SubElement(item, "enclosure", {"url": download, "length": length[1], "type": "application/zip",
                                 f"{{{SPARKLE}}}edSignature": signature[1]})
ET.indent(root)
ET.ElementTree(root).write(args.output, encoding="utf-8", xml_declaration=True)
