"""Build deterministic releases from an explicit list, excluding device and local files."""
from hashlib import sha256
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
PLUGIN = "substack.koplugin"
RUNTIME = (
    "_meta.lua", "main.lua", "substack_api.lua", "substack_client.lua",
    "substack_db.lua", "substack_feed.lua", "substack_native.lua", "substack_utils.lua",
    "substack_topics.lua", "substack_bookorbit.lua", "substack_bookorbit_home.lua", "substack_bookorbit_tabs.lua", "substack_bookorbit_cleanup.lua", "substack_bookorbit_covers.lua",
    "LICENSE.txt",
)
DOCS = (
    "README.md", "CREDITS.md", "CHANGELOG.md", "CONTRIBUTING.md",
    "docs/PRIVACY.md", "docs/preview.svg",
)
SOURCE = (
    ".gitignore", ".github/workflows/tests.yml", "LICENSE.txt", "tools/build.py", "tests/run.py",
    "tests/stubs.lua", "tests/scenarios.lua", "tests/navigation.lua", "tests/bookorbit.lua", "tests/bookorbit_home.lua", "tests/bookorbit_compact.lua", "tests/bookorbit_tabs.lua", "tests/bookorbit_cleanup.lua", "tests/bookorbit_covers.lua", "tests/requirements.txt",
)


def read(relative):
    file = ROOT / relative
    if file.is_symlink() or not file.resolve().is_relative_to(ROOT):
        raise ValueError(f"Refusing link outside source tree: {relative}")
    return file.read_bytes()


def archive(filename, folder, mapping):
    path = DIST / filename
    with ZipFile(path, "w") as out:
        for name, source in sorted(mapping.items()):
            info = ZipInfo(f"{folder}/{name}", (2000, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, read(source), compress_type=ZIP_DEFLATED, compresslevel=9)
    with ZipFile(path) as check:
        if check.testzip() or len(check.namelist()) != len(mapping):
            raise RuntimeError(f"Broken archive: {filename}")
    print(f"{filename}  ({len(mapping)} files)")
    return f"{sha256(path.read_bytes()).hexdigest()}  {filename}\n"


def main():
    version = re.search(rb'version\s*=\s*"([0-9a-z.-]+)"', read(f"{PLUGIN}/_meta.lua"))[1].decode()
    if read("LICENSE.txt") != read(f"{PLUGIN}/LICENSE.txt"):
        raise ValueError("Keep both license copies identical")
    if set(RUNTIME) != {p.name for p in (ROOT / PLUGIN).glob("*.lua")} | {"LICENSE.txt"}:
        raise ValueError("Review plugin modules and update RUNTIME")
    DIST.mkdir(exist_ok=True)
    runtime = {name: f"{PLUGIN}/{name}" for name in RUNTIME}
    docs = {name: name for name in DOCS}
    install = {**runtime, **docs}
    sources = {name: name for name in (*runtime.values(), *DOCS, *SOURCE)}
    checksums = archive(f"{PLUGIN}-v{version}.zip", PLUGIN, install)
    checksums += archive(f"substack-native-v{version}-source.zip", "substack-native", sources)
    (DIST / "SHA256SUMS.txt").write_text(checksums, encoding="ascii")


if __name__ == "__main__":
    main()
