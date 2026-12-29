#!/usr/bin/env python3
"""Builds shared/pictures/ and shared/catalog.json from shared/picture-sources.json.

  scripts/import_pictures.py                 download and convert whatever is missing
  scripts/import_pictures.py --check         verify that files, catalog and sources agree
  scripts/import_pictures.py --add photo.jpg --id lake-dawn --category nature \\
      --en "Lake at Dawn" --fr "Lac à l'aube" --author "Your Name" --license "CC0"

Own pictures are converted in place by --add; the original file is not needed afterwards.
Pictures without a known source and licence are refused. Needs Pillow.
"""
import argparse
import concurrent.futures
import io
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

from PIL import Image, ImageCms, ImageOps

ROOT = pathlib.Path(__file__).resolve().parent.parent
SHARED = ROOT / "shared"
SOURCES = SHARED / "picture-sources.json"
CATALOG = SHARED / "catalog.json"
PICTURES = SHARED / "pictures"
MAX_SIDE = 2800
MIN_SIDE = 2000
CATEGORIES = {"nature", "animals", "cities", "art", "space", "food"}
LICENSES = {"CC0", "Public domain", "NASA media guidelines"}
WIKIMEDIA = threading.Lock()
Image.MAX_IMAGE_PIXELS = 400_000_000


def problems(entry):
    found = [f"missing {key}" for key in ("id", "category", "title", "author", "source", "license") if not entry.get(key)]
    if entry.get("category") not in CATEGORIES:
        found.append(f"unknown category {entry.get('category')}")
    if entry.get("license") not in LICENSES:
        found.append(f"licence not allowed: {entry.get('license')}")
    if not str(entry.get("source", "")).startswith("https://"):
        found.append("source must be an https address")
    found += [f"missing {lang} title" for lang in ("en", "fr") if not (entry.get("title") or {}).get(lang)]
    return found


def convert(data, entry):
    image = ImageOps.exif_transpose(Image.open(io.BytesIO(data)))
    profile = image.info.get("icc_profile")
    if profile and image.mode == "RGB":
        srgb = ImageCms.createProfile("sRGB")
        image = ImageCms.profileToProfile(image, ImageCms.ImageCmsProfile(io.BytesIO(profile)), srgb)
    image = image.convert("RGB")
    if crop := entry.get("crop"):  # left, top, right, bottom as fractions
        w, h = image.size
        image = image.crop((round(crop[0] * w), round(crop[1] * h), round(crop[2] * w), round(crop[3] * h)))
    if max(image.size) < MIN_SIDE:
        raise ValueError(f"too small: {image.size}")
    image.thumbnail((MAX_SIDE, MAX_SIDE), Image.Resampling.LANCZOS)
    PICTURES.mkdir(parents=True, exist_ok=True)
    # Drop everything the original carried: EXIF, GPS, XMP and comments can hold private details.
    image.info = {}
    image.save(PICTURES / f"{entry['id']}.jpg", quality=82, optimize=True, progressive=True)


def download(entry):
    request = urllib.request.Request(entry["download"], headers={"User-Agent": "JigsawImageFetch/1.0"})
    if urllib.parse.urlsplit(entry["download"]).hostname != "upload.wikimedia.org":
        with urllib.request.urlopen(request, timeout=90) as response:
            data = response.read()
    else:
        # Wikimedia limits automated clients: one at a time, standard thumbnail sizes, and wait when told to.
        with WIKIMEDIA:
            for attempt in range(4):
                time.sleep(2)
                try:
                    with urllib.request.urlopen(request, timeout=90) as response:
                        data = response.read()
                    break
                except urllib.error.HTTPError as error:
                    if error.code != 429 or attempt == 3:
                        raise
                    time.sleep(min(int(error.headers.get("Retry-After") or 20), 120) + 1)
    convert(data, entry)


def write_catalog(sources):
    keys = ("id", "category", "title", "author", "source", "license")
    pictures = [{**{k: e[k] for k in keys}, "file": f"{e['id']}.jpg"} for e in sources]
    CATALOG.write_text(json.dumps({"pictures": pictures}, ensure_ascii=False, indent=2) + "\n")


def check(sources):
    errors = [f"{e.get('id')}: {p}" for e in sources for p in problems(e)]
    ids = [e["id"] for e in sources]
    errors += [f"duplicate id {i}" for i in set(ids) if ids.count(i) > 1]
    files = {p.name for p in PICTURES.iterdir()}
    catalog = json.loads(CATALOG.read_text())["pictures"]
    listed = {p["file"] for p in catalog}
    errors += [f"no file for {f}" for f in sorted(listed - files)]
    errors += [f"no catalog entry for {f}" for f in sorted(files - listed)]
    if [p["id"] for p in catalog] != ids:
        errors.append("catalog.json is out of date")
    for name in sorted(files & listed):
        with Image.open(PICTURES / name) as image:
            if max(image.size) < MIN_SIDE or not 0.5 <= image.width / image.height <= 2:
                errors.append(f"{name}: unsuitable size {image.size}")
            if image.getexif() or {"exif", "xmp", "comment", "photoshop"} & set(image.info):
                errors.append(f"{name}: contains metadata")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--add", type=pathlib.Path, metavar="FILE")
    for name in ("id", "category", "en", "fr", "author", "license"):
        parser.add_argument(f"--{name}")
    parser.add_argument("--source", help="https address to credit; defaults to the project's own")
    args = parser.parse_args()
    sources = json.loads(SOURCES.read_text())

    if args.add:
        entry = {"id": args.id, "category": args.category, "title": {"en": args.en, "fr": args.fr}, "author": args.author,
                 "source": args.source or "https://creativecommons.org/publicdomain/zero/1.0/", "license": args.license}
        if found := problems(entry) + (["id already used"] if any(e["id"] == args.id for e in sources) else []):
            return "Refused: " + "; ".join(found)
        convert(args.add.read_bytes(), entry)
        sources.append(entry)
        SOURCES.write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n")
    elif not args.check:
        if bad := [f"{e.get('id')}: {', '.join(p)}" for e in sources if (p := problems(e))]:
            return "Refused:\n" + "\n".join(bad)
        missing = [e for e in sources if e.get("download") and not (PICTURES / f"{e['id']}.jpg").exists()]
        failed = False
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            jobs = {pool.submit(download, e): e["id"] for e in missing}
            for job in concurrent.futures.as_completed(jobs):
                if error := job.exception():
                    failed = True
                    print(f"{jobs[job]}: {error}", file=sys.stderr)
        if failed:
            return "Some pictures failed; run again to retry them."

    if not args.check:
        write_catalog(sources)
    if errors := check(sources):
        return "\n".join(errors)
    size = sum(p.stat().st_size for p in PICTURES.iterdir()) / 1e6
    print(f"{len(sources)} pictures, {size:.0f} MB, all credited")
    return 0


if __name__ == "__main__":
    sys.exit(main())
