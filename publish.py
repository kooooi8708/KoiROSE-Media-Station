"""Append a stable GitHub Release to the signed, multi-extension schema 1 feed."""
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
from verify import ID_PATTERN, VERSION, PUBLIC, ROOT, require, verify


def number(version):
    require(re.fullmatch(VERSION, version), "expected X.Y.Z")
    return tuple(map(int, version.split(".")))


def signing_key():
    from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
    seed = base64.urlsafe_b64decode(os.environ["ROSEX_SIGNING_KEY"].strip() + "=")
    key = Ed25519PrivateKey.from_private_bytes(seed)
    public = key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
    require(public == base64.urlsafe_b64decode(PUBLIC + "="), "signing key mismatch")
    return key


def publish(tag, asset, notes):
    source = verify()
    with zipfile.ZipFile(asset) as archive:
        names = archive.namelist()
        require(len(names) == len(set(names)), "duplicate archive entry")
        require(archive.getinfo("plugin.evc").file_size > 0, "missing bytecode")
        require(archive.testzip() is None, "corrupt package")
        m = json.loads(archive.read("manifest.json"))
    plugin, version = m["id"], m["version"]
    require(re.fullmatch(ID_PATTERN, plugin), "invalid extension ID")
    new = number(version)
    tags = {f"{plugin}-v{version}"}
    if plugin == "imw.media-station":
        tags.update({f"media-station-v{version}", f"v{version}"})
    require(tag in tags, f"expected {plugin}-v{version}")
    require(all(isinstance(m[k], str) and m[k].strip() for k in ("name", "api")), "manifest")
    for field in ("netHosts", "permissions"):
        m.setdefault(field, [])
        require(isinstance(m[field], list) and all(isinstance(i, str) for i in m[field]), field)
    ext = next((e for e in source["extensions"] if e["id"] == plugin), None)
    if ext is None:
        ext = dict(id=plugin, category="工具", versions=[])
        source["extensions"].append(ext)
    versions = ext["versions"]
    digest = hashlib.sha256(asset.read_bytes()).hexdigest()
    if any(v["version"] == version and v["sha256"] == digest for v in versions):
        print("Already published")
        return
    require(all(new > number(v["version"]) for v in versions), "downgrade or reused version")
    ext.update(name=m["name"], author=m.get("author") or "", description=m.get("description") or "")
    for name in ("homepage", "icon", "locales"):
        if m.get(name):
            ext[name] = m[name]
        else:
            ext.pop(name, None)
    now = datetime.now(timezone.utc)
    require(now > datetime.fromisoformat(source["updatedAt"].replace("Z", "+00:00")), "clock")
    stamp = now.isoformat().replace("+00:00", "Z")
    path = Path("packages") / f"{plugin}-{version}.rosex"
    require(not path.exists(), "asset exists")
    versions.append(dict(version=version, channel="stable", api=m["api"], url=ROOT + str(path),
                         sha256=digest, size=asset.stat().st_size, permissions=m["permissions"],
                         netHosts=m["netHosts"], platforms=m.get("platforms"),
                         publishedAt=stamp, changelog=notes.strip()))
    source["updatedAt"] = stamp
    raw = (json.dumps(source, ensure_ascii=False, indent=2) + "\n").encode()
    signature = signing_key().sign(raw)
    shutil.copyfile(asset, path)
    Path("index.json").write_bytes(raw)
    Path("index.json.sig").write_bytes(base64.urlsafe_b64encode(signature).rstrip(b"=") + b"\n")
    verify()


if __name__ == "__main__":
    signing_key()
    if sys.argv[1] == "verify":
        verify()
        print("Signature, packages and configured signing key verified")
    else:
        publish(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]).read_text())
