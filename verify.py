import base64
import hashlib
import json
import re
from pathlib import Path
import zipfile
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

PUBLIC = "5B9Q4uUtcqZSdFBAx8482U_ZhteN722H8dHO_zRi03g"
ROOT = "https://raw.githubusercontent.com/kooooi8708/KoiROSE-Media-Station/subscription/"
ID_PATTERN = r"[a-z0-9]+(?:[._-][a-z0-9]+)+"
VERSION = r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}"


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def verify():
    raw = Path("index.json").read_bytes()
    sig = Path("index.json.sig").read_text().strip()
    key = Ed25519PublicKey.from_public_bytes(base64.urlsafe_b64decode(PUBLIC + "="))
    key.verify(base64.urlsafe_b64decode(sig + "=="), raw)
    source = json.loads(raw)
    require(source["schema"] == 1 and source["publicKey"] == "ed25519:" + PUBLIC, "source")
    seen = set()
    require(source["extensions"], "empty library")
    for ext in source["extensions"]:
        plugin = ext["id"]
        require(re.fullmatch(ID_PATTERN, plugin) and plugin not in seen, "extension id")
        seen.add(plugin)
        verify_versions(plugin, ext["versions"])
    return source


def verify_versions(plugin, versions):
    seen = set()
    require(versions, "empty versions")
    for v in versions:
        version = v["version"]
        require(re.fullmatch(VERSION, version) and version not in seen, "version")
        seen.add(version)
        path = Path("packages") / f"{plugin}-{v['version']}.rosex"
        require(v["url"] == ROOT + str(path) and v["channel"] == "stable", "URL/channel")
        require(path.stat().st_size == v["size"], "size")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == v["sha256"], "hash")
        with zipfile.ZipFile(path) as z:
            manifest = json.loads(z.read("manifest.json"))
            require(z.testzip() is None and z.getinfo("plugin.evc").file_size > 0, "archive")
            require(manifest["id"] == plugin, "manifest id")
            for field in ("version", "api", "permissions", "netHosts", "platforms"):
                require(manifest.get(field, [] if field in ("permissions", "netHosts") else None) == v[field], field)



if __name__ == "__main__":
    print(verify()["updatedAt"], ROOT + "index.json#key=" + PUBLIC)
