#!/usr/bin/env python3
"""Adaugă o versiune nouă în sursa SideStore (format AltStore source v2). Doar stdlib."""
import argparse
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

MAX_VERSIONS = 20


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--source", required=True, help="source.json de actualizat (creat din template dacă lipsește)")
    p.add_argument("--template", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--notes", default="")
    p.add_argument("--ipa", required=True)
    p.add_argument("--download-url", required=True)
    p.add_argument("--icon-url", required=True)
    p.add_argument("--min-os", default="26.0")
    a = p.parse_args()

    source_path = Path(a.source)
    template = json.loads(Path(a.template).read_text(encoding="utf-8"))
    if source_path.exists():
        data = json.loads(source_path.read_text(encoding="utf-8"))
    else:
        data = template

    # Metadatele vin mereu din template (se pot edita în repo); versiunile se păstrează.
    old_versions = data["apps"][0].get("versions", [])
    data = {**template, "news": data.get("news", [])}
    app = {**template["apps"][0], "versions": old_versions, "iconURL": a.icon_url}
    data["iconURL"] = a.icon_url

    entry = {
        "version": a.version,
        "buildVersion": str(a.build),
        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": a.notes or f"Versiunea {a.version}",
        "downloadURL": a.download_url,
        "size": os.path.getsize(a.ipa),
        "minOSVersion": a.min_os,
    }
    versions = [v for v in app["versions"] if v.get("version") != a.version]
    app["versions"] = ([entry] + versions)[:MAX_VERSIONS]
    data["apps"] = [app]

    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"source.json: {a.version} ({a.build}), {len(app['versions'])} versiuni")
    return 0


if __name__ == "__main__":
    sys.exit(main())
