"""Append a stable GitHub Release to the signed, single-extension schema 1 feed."""
import base64
import hashlib
import json
import os
import re
import shutil
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from verify import ID, ROOT, require, verify


def number(version):
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version), "expected X.Y.Z")
    return tuple(map(int, version.split(".")))


def publish(tag, asset, notes):
    source = verify()
    ext = source["extensions"][0]
    versions = ext["versions"]
    version = tag.removeprefix("v")
    require(tag == "v" + version and asset.name == f"{ID}-{version}.rosex", "asset/tag")
    new = number(version)
    digest = hashlib.sha256(asset.read_bytes()).hexdigest()
    if any(v["version"] == version and v["sha256"] == digest for v in versions):
        print("Already published")
        return
    require(new > max(number(v["version"]) for v in versions), "downgrade or reused version")
    with zipfile.ZipFile(asset) as archive:
        require(archive.namelist().count("manifest.json") == 1, "manifest")
        m = json.loads(archive.read("manifest.json"))
    require(m["id"] == ID and m["version"] == version, "wrong extension or version")
    for name in ["name", "description", "author", "homepage", "icon", "locales"]:
        if name in m:
            ext[name] = m[name]
        else:
            ext.pop(name, None)
    now = datetime.now(timezone.utc)
    require(now > datetime.fromisoformat(source["updatedAt"].replace("Z", "+00:00")), "clock")
    stamp = now.isoformat().replace("+00:00", "Z")
    path = Path("packages") / asset.name
    require(not path.exists(), "asset exists")
    versions.append(dict(version=version, channel="stable", api=m["api"], url=ROOT + str(path),
                         sha256=digest, size=asset.stat().st_size, permissions=m["permissions"],
                         netHosts=m["netHosts"], platforms=m.get("platforms"),
                         publishedAt=stamp, changelog=notes.strip()))
    source["updatedAt"] = stamp
    raw = (json.dumps(source, ensure_ascii=False, indent=2) + "\n").encode()
    seed = base64.urlsafe_b64decode(os.environ["ROSEX_SIGNING_KEY"].strip() + "=")
    signature = Ed25519PrivateKey.from_private_bytes(seed).sign(raw)
    shutil.copyfile(asset, path)
    Path("index.json").write_bytes(raw)
    Path("index.json.sig").write_bytes(base64.urlsafe_b64encode(signature).rstrip(b"=") + b"\n")
    verify()


if __name__ == "__main__":
    publish(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]).read_text())
