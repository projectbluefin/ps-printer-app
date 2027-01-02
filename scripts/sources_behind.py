#!/usr/bin/env python3
"""Report bundled releases that trail their Fedora or upstream reference."""

import argparse
import json
import re
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import xmlrpc.client
from pathlib import Path
from xml.parsers.expat import ExpatError

# Match the stable Fedora release used by the Utah Packages source check.
FEDORA_RELEASE = "F44"
SOURCES = {
    "hplip-hpps": ("printer-app", r"url: sourceforge:hplip/hplip-([\d.]+)\.tar\.gz", "hplip"),
    "hplip-ps": ("printer-app", r"ref: debian/(\d+(?:\.\d+)+)[+\-][^\s]+", "hplip"),
    "pyppd": ("printer-app", r"ref: release-(\d+-\d+-\d+)(?:-\d+-g[0-9a-f]+)?", "pyppd"),
    "buildstream-plugins-community": (
        "plugins", r"url: pypi:\S*/buildstream_plugins_community-([\d.]+)\.tar\.gz",
        "python-buildstream-plugins-community",
    ),
}
STATE = re.compile(r"<!-- sources-behind: (\[.*?\]) -->")


def version_key(version):
    return tuple(map(int, version.split(".")))


def newest(versions):
    return max(versions, key=version_key, default=None)


def fetch(url, data=None, content_type="application/json"):
    request = urllib.request.Request(
        url, data=data, headers={"Accept": content_type, "Content-Type": content_type,
                                 "User-Agent": "ps-printer-app source check"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read()


def fedora_version(package):
    query = urllib.parse.urlencode({
        "packages": package, "releases": FEDORA_RELEASE, "status": "stable", "rows_per_page": 50,
    })
    updates = json.loads(fetch(f"https://bodhi.fedoraproject.org/updates/?{query}"))["updates"]
    nvrs = [build["nvr"] for update in updates for build in update["builds"]]
    pattern = re.compile(rf"{re.escape(package)}-(\d+(?:\.\d+)*)-[^-]+")
    versions = [match[1] for nvr in nvrs if (match := pattern.fullmatch(nvr))]
    if versions:
        return newest(versions)

    # Bodhi has no entry for packages that have never had a stable update.
    call = xmlrpc.client.dumps(
        (FEDORA_RELEASE.lower(), None, False, None, True, package), "listTagged", allow_none=True
    )
    payload = fetch("https://koji.fedoraproject.org/kojihub", call.encode(), "text/xml")
    builds = xmlrpc.client.loads(payload)[0][0]
    return newest(match[1] for build in builds if (match := pattern.fullmatch(build["nvr"])))


def upstream_version(package):
    if package == "hplip":
        feed = ET.fromstring(fetch("https://sourceforge.net/projects/hplip/rss?path=/hplip",
                                   content_type="application/rss+xml"))
        versions = [match[1] for link in feed.findall("./channel/item/link")
                    if (match := re.search(r"/hplip-(\d+(?:\.\d+)+)\.tar\.gz(?:/|$)", link.text or ""))]
        return newest(versions), "HP on SourceForge"
    if package == "pyppd":
        tags = json.loads(fetch("https://api.github.com/repos/OpenPrinting/pyppd/tags?per_page=100"))
        versions = [match[1].replace("-", ".") for tag in tags
                    if (match := re.fullmatch(r"release-(\d+-\d+-\d+)", tag["name"]))]
        return newest(versions), "OpenPrinting on GitHub"
    document = json.loads(fetch("https://pypi.org/pypi/buildstream-plugins-community/json"))
    versions = [version for version, files in document["releases"].items()
                if re.fullmatch(r"\d+(?:\.\d+)*", version)
                and any(not item["yanked"] for item in files)]
    return newest(versions), "PyPI"


def compare(elements, fedora=fedora_version, upstream=upstream_version):
    results = {}
    references = {}
    for name, (directory, pattern, package) in SOURCES.items():
        try:
            contents = (elements / directory / f"{name}.bst").read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            results[name] = ("failed", "", "", "")
            continue
        pin = re.search(pattern + r"(?=\s|$)", contents)
        if not pin:
            results[name] = ("uncovered", "", "", "")
            continue
        shipped = pin[1].replace("-", ".")
        if package not in references:
            try:
                # Fedora can carry an older pyppd than the OpenPrinting release tags.
                latest = None if package == "pyppd" else fedora(package)
                latest, source = (latest, f"Fedora {FEDORA_RELEASE[1:]}") if latest else upstream(package)
                references[package] = (latest, source)
            except (OSError, ValueError, KeyError, TypeError, ET.ParseError, ExpatError, xmlrpc.client.Error):
                references[package] = (None, None)
        latest, source = references[package]
        if latest is None:
            state = "failed" if source is None else "uncovered"
        else:
            state = "behind" if version_key(shipped) < version_key(latest) else "current"
        results[name] = (state, shipped, latest, source)
    return results


def decide(results, previous):
    behind = {name for name, item in results.items() if item[0] == "behind"}
    unchecked = {name for name, item in results.items() if item[0] in ("failed", "uncovered")}
    if previous is None:
        return ("open" if behind else "none"), sorted(behind)
    before = set(previous)
    behind |= before & unchecked
    if not behind:
        return "close", []
    return ("update" if behind == before else "comment"), sorted(behind)


def render(results, behind, run_url):
    lines = [
        "**Summary:** The printer app bundles outside software to print jobs and list supported printers. "
        "This daily check shows where newer releases are available so maintainers can review them.",
        "", "---", "", f"Last run: {run_url}. The check only reports versions.", "",
        "| Bundled source | Shipped | Reference | Status |",
        "|---|---|---|---|",
    ]
    for name, (state, shipped, latest, source) in results.items():
        reference = f"{latest} ({source})" if latest else ""
        status = {"behind": "Behind", "current": "Current", "failed": "Check failed",
                  "uncovered": "Not covered"}[state]
        if name in behind and state != "behind":
            status += " (previously behind)"
        lines.append(f"| {name} | {shipped} | {reference} | {status} |")
    lines += ["", f"<!-- sources-behind: {json.dumps(behind)} -->", ""]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--elements", type=Path, default=Path("elements"))
    parser.add_argument("--previous", type=Path)
    parser.add_argument("--run-url", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    previous = None
    if args.previous:
        match = STATE.search(args.previous.read_text())
        if not match:
            parser.error("tracking issue is missing its source state")
        previous = json.loads(match[1])
    results = compare(args.elements)
    action, behind = decide(results, previous)
    args.output.write_text(render(results, behind, args.run_url))
    print(action)


if __name__ == "__main__":
    main()
