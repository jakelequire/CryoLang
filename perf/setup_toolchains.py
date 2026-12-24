"""Download the extra language toolchains into perf/toolchains, without admin or PATH changes.

    python perf/setup_toolchains.py

Each archive comes from the project's own release host, is checked against the published
hash where one is listed, and unpacks into a directory of its own. Delete perf/toolchains
to uninstall everything. LuaJIT ships as source only and is built with the installed gcc.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import urllib.request

PERF = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(PERF, "toolchains")
DOWNLOADS = os.path.join(ROOT, "_downloads")
TAR = os.path.join(os.environ["SystemRoot"], "System32", "tar.exe")  # bsdtar: zip and 7z
AGENT = {"User-Agent": "toolchain-setup"}

GITHUB = "https://github.com/"
ARCHIVES = [
    ("zig", "https://ziglang.org/download/0.17.1/zig-x86_64-windows-0.17.1.zip",
     "sha256:b03f477a1943673e02aca0f570e8030dffd536ce1f45cbc4d3326ec31159562e"),
    ("odin", GITHUB + "odin-lang/Odin/releases/download/dev-2026-12a/odin-windows-amd64-dev-2026-12a-christmas.zip",
     "sha256:d5553b2200d810cdaf8b0a5bb9926a9b69d5626e7d857640327395a8045400d3"),
    ("ldc", GITHUB + "ldc-developers/ldc/releases/download/v1.43.0/ldc2-1.43.0-windows-x64.7z",
     "sha256:60ae3d5e34287aa25433c7550520060a52f9f212e3d5ff6472a9067d8d17e47e"),
    ("ruby", GITHUB + "oneclick/rubyinstaller2/releases/download/RubyInstaller-4.0.10-1/rubyinstaller-4.0.10-1-x64.7z",
     "sha256:0d8f693bb4027378d2c92c285c0bb405f9825623bfbf2caad0d52acabbd4978c"),
    ("bun", GITHUB + "oven-sh/bun/releases/download/bun-v1.5.0/bun-windows-x64.zip",
     "sha256:a0d14cdac6a3b97cb232fa0786fd371f2634241067e3e6b7f0ed73dcb3054511"),
    ("nim", "https://nim-lang.org/download/nim-2.4.4_x64.zip",
     "url:https://nim-lang.org/download/nim-2.4.4_x64.zip.sha256"),
    ("pypy", "https://downloads.python.org/pypy/pypy3.12-v8.1.1-win64.zip",
     "page:https://pypy.org/checksums.html"),
]


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120) as reply:
        return reply.read()


def dotnet_archive():
    data = json.loads(get("https://builds.dotnet.microsoft.com/dotnet/release-metadata/10.0/releases.json"))
    version = data["latest-sdk"]
    for release in data["releases"]:
        for sdk in release.get("sdks", [release["sdk"]]):
            if sdk["version"] == version:
                for item in sdk["files"]:
                    if item["name"] == "dotnet-sdk-win-x64.zip":
                        return ("dotnet", item["url"], "sha512:" + item["hash"].lower())
    raise SystemExit("no .NET SDK archive found")


def check(path, expected):
    kind, _, value = expected.partition(":")
    algorithm = "sha512" if kind == "sha512" else "sha256"
    with open(path, "rb") as handle:
        actual = hashlib.file_digest(handle, algorithm).hexdigest()
    if kind in ("url", "page"):
        good = actual in get(value).decode("utf-8", "replace").lower()
    else:
        good = actual == value
    if not good:
        os.remove(path)
        raise SystemExit(f"HASH MISMATCH for {path}: {actual}")
    return actual


def install(name, url, expected):
    target = os.path.join(ROOT, name)
    if os.path.isdir(target):
        print(f"{name}: already there", flush=True)
        return
    archive = os.path.join(DOWNLOADS, url.rsplit("/", 1)[1])
    subprocess.run(["curl", "-sSfL", "-o", archive, url], check=True)
    digest = check(archive, expected)
    partial = target + ".partial"
    shutil.rmtree(partial, ignore_errors=True)
    os.makedirs(partial)
    subprocess.run([TAR, "-xf", archive, "-C", partial], check=True)
    os.rename(partial, target)
    os.remove(archive)
    print(f"{name}: ok, hash {digest[:16]}", flush=True)


def main():
    os.makedirs(DOWNLOADS, exist_ok=True)
    failed = []
    for entry in ARCHIVES + [dotnet_archive()]:
        try:
            install(*entry)
        except (Exception, SystemExit) as error:
            failed.append(entry[0])
            print(f"{entry[0]}: FAILED {error}", flush=True)
    luajit = os.path.join(ROOT, "luajit")
    if not os.path.isdir(luajit):
        subprocess.run(["git", "clone", "-q", "https://luajit.org/git/luajit.git", luajit], check=True)
    if not os.path.isfile(os.path.join(luajit, "src", "luajit.exe")):
        subprocess.run(["make", "-C", os.path.join(luajit, "src"), "CC=gcc", "-s"], check=True)
    print("failed: " + (", ".join(failed) or "none"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
