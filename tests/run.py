"""Offline Lua 5.1 integration harness. Uses real ZIP, XML, SQLite and temporary files."""
import base64
import html
import io
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import xml.etree.ElementTree as ET
import zipfile

from lupa.lua51 import LuaRuntime, lua_type

ROOT = Path(__file__).resolve().parents[1]
lua = LuaRuntime(encoding=None, unpack_returned_tuples=True)
g = lua.globals()


def to_lua(obj):
    if isinstance(obj, (list, tuple)):
        return lua.table_from([to_lua(item) for item in obj])
    if isinstance(obj, dict):
        return lua.table_from({to_lua(k): to_lua(v) for k, v in obj.items()})
    if isinstance(obj, str):
        return obj.encode()
    return obj


def from_lua(value):
    if lua_type(value) == "table":
        keys = list(value.keys())
        if keys and set(keys) == set(range(1, len(keys) + 1)):
            return [from_lua(value[i]) for i in range(1, len(keys) + 1)]
        return {from_lua(k): from_lua(value[k]) for k in keys}
    return value.decode() if isinstance(value, bytes) else value


def sql(query, *values):
    query = query.decode()
    args = [v.decode() if isinstance(v, bytes) and v != PNG else v for v in values]
    rows = []
    for statement in query.split(";"):
        if statement.strip():
            rows = db.execute(statement, args).fetchall()
    return to_lua(rows)


PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUB"
    "AScY42YAAAAASUVORK5CYII="
)
books = []


def add_entry(name, content, method):
    kind = zipfile.ZIP_STORED if method == b"store" else zipfile.ZIP_DEFLATED
    writer.writestr(name.decode(), content, compress_type=kind)


def begin(path):
    global writer
    writer = zipfile.ZipFile(os.fsdecode(path), "w")


def end():
    writer.close()
    books.append(Path(writer.filename).read_bytes())


def validate(data):
    with zipfile.ZipFile(io.BytesIO(data)) as book:
        assert book.testzip() is None
        first = book.infolist()[0]
        assert first.filename == "mimetype" and first.compress_type == 0
        assert book.read("mimetype") == b"application/epub+zip"
        for name in book.namelist():
            if name.endswith((".xml", ".opf", ".ncx", ".xhtml")):
                root = ET.fromstring(book.read(name))
                for item in root.findall(".//{*}item"):
                    assert "OEBPS/" + item.get("href") in book.namelist()
                for img in root.findall(".//{*}img"):
                    assert book.read("OEBPS/" + img.get("src")) == PNG
                assert not root.findall(".//{*}script")
        xhtml = book.read("OEBPS/article.xhtml")
        assert b"forbidden" not in xhtml and b"javascript:" not in xhtml
        assert b"substack.sid" not in xhtml
        ids = {node.get("id") for node in ET.fromstring(xhtml).iter() if node.get("id")}
        toc = ET.fromstring(book.read("OEBPS/toc.ncx"))
        anchors = [node.get("src") for node in toc.findall(".//{*}content")]
        assert anchors and anchors[0] == "article.xhtml"
        for item in anchors[1:]:
            assert item.split("#", 1)[1] in ids
        if b"A walk before breakfast" in xhtml:
            assert len(anchors) == 3
        return xhtml


def attributes(path, key=None):
    path = Path(os.fsdecode(path))
    if not path.exists():
        return None
    if key == b"modification":
        return int(path.stat().st_mtime)
    return b"directory" if path.is_dir() else b"file"


def run():
    global db
    os.chdir(ROOT)
    for file in (ROOT / "substack.koplugin").glob("*.lua"):
        lua.compile(file.read_bytes())
    g.sql = sql
    g.png = PNG
    g.decode_json = lambda s: to_lua(json.loads(s))
    g.encode_json = lambda t: json.dumps(from_lua(t)).encode()
    g.decode_entities = lambda text: html.unescape(text.decode()).encode()
    g.begin_zip, g.end_zip, g.add_entry = begin, end, add_entry
    g.entries = lambda: to_lua(writer.namelist())
    g.attributes = attributes
    g.mkdir = lambda path: os.mkdir(path) or True
    g.ls = lambda path: to_lua(os.listdir(path))
    with tempfile.TemporaryDirectory() as tmp:
        g.root = os.fsencode(tmp)
        reference = os.environ.get("SUBSTACK_BOOKORBIT_PLUGIN")
        g.bookorbit_reference = os.fsencode(reference) if reference else None
        db = sqlite3.connect(":memory:", isolation_level=None)
        lua.execute((ROOT / "tests" / "stubs.lua").read_bytes())
        lua.execute((ROOT / "tests" / "scenarios.lua").read_bytes())
        lua.execute((ROOT / "tests" / "navigation.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit_home.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit_compact.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit_tabs.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit_cleanup.lua").read_bytes())
        lua.execute((ROOT / "tests" / "bookorbit_covers.lua").read_bytes())
        assert not db.execute("SELECT 1 FROM posts").fetchall()
        assert not db.execute("SELECT 1 FROM images").fetchall()
        assert list(Path(tmp).glob("substack_native/post-*.epub"))
        assert not list(Path(tmp).glob("substack_native/*.part"))
        db.close()
    pages = [validate(book) for book in books]
    assert b"A walk before breakfast" in pages[0]
    assert any(b"images/i1.png" in page for page in pages)
    assert any(b"Old article" in page for page in pages)
    print(f"PASS  {len(books)} EPUBs, XML, links, image bytes, SQLite and persistent article storage")


if __name__ == "__main__":
    run()
