"""Verify the flat APT repository and the exact LyricLockscreen binaries."""
from email.parser import Parser
from hashlib import sha256
from http.client import HTTPException
from pathlib import Path
import sys
import time
from urllib.request import urlopen

BASE = "https://repo.xpwn.cn/"
PACKAGE = "com.rick.lyriclockscreen"
TWEAKS = (PACKAGE, "cn.xpwn.correct", "com.akeboshi.translyrics")
ARCHES = {"iphoneos-arm", "iphoneos-arm64", "iphoneos-arm64e"}


def fetch(path):
    with urlopen(BASE + path, timeout=20) as response:
        return response.read()


def verify(directory):
    release = Parser().parsestr(fetch("Release").decode())
    if "main" not in release.get("Components", "").split():
        raise ValueError("Missing main component in Release")
    if set(release.get("Architectures", "").split()) != ARCHES:
        raise ValueError("Incomplete architecture list in Release")
    index = fetch("Packages")
    checksums = [line.split() for line in release.get("SHA256", "").splitlines()]
    if [sha256(index).hexdigest(), str(len(index)), "Packages"] not in checksums:
        raise ValueError("Release does not match Packages")

    # The server keeps one complete version per tweak in the active index.
    seen = {name: set() for name in TWEAKS}
    versions = {}
    local = {path.name: path for path in directory.glob(f"{PACKAGE}_*.deb")}
    if len(local) != len(ARCHES):
        raise ValueError("Expected three local LyricLockscreen packages")
    for stanza in index.decode().strip().split("\n\n"):
        fields = Parser().parsestr(stanza)
        name = fields["Package"]
        if name not in seen:
            continue
        arch = fields["Architecture"]
        version = fields["Version"]
        if arch not in ARCHES or arch in seen[name]:
            raise ValueError(f"Unexpected or duplicate architecture for {name}: {arch}")
        if not version or versions.setdefault(name, version) != version:
            raise ValueError(f"Inconsistent package versions for {name}")
        seen[name].add(arch)
        if name != PACKAGE:
            continue

        filename = f"{name}_{version}_{arch}.deb"
        if filename not in local or fields["Filename"] != "debs/" + filename:
            raise ValueError(f"Unexpected published package: {filename}")
        expected = local[filename].read_bytes()
        if fields["Size"] != str(len(expected)) or fields["SHA256"] != sha256(expected).hexdigest():
            raise ValueError(f"Incorrect Packages entry for {filename}")
        if fetch(fields["Filename"]) != expected:
            raise ValueError(f"Published bytes differ from the build for {filename}")
        print("Verified", filename)

    for name, arches in seen.items():
        if arches != ARCHES:
            raise ValueError(f"Missing packages for {name}: {sorted(ARCHES - arches)}")
        print("Complete", name, versions[name])


if __name__ == "__main__":
    # An index refresh can race a cached Release or Packages response.
    for attempt in range(4):
        try:
            verify(Path(sys.argv[1]))
            break
        except (HTTPException, OSError, ValueError):
            if attempt == 3:
                raise
            time.sleep(5)
