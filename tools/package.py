"""Build and verify a release containing only the runtime files."""
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZIP_DEFLATED, ZipFile

toc = Path("DaddyPower.toc")
files = [toc.name, "Bindings.xml"] + [
    line for line in toc.read_text().splitlines() if line and not line.startswith("#")
]
for folder in ("Media", "Libs"):
    files += sorted(str(path) for path in Path(folder).rglob("*") if path.is_file())
ElementTree.parse("Bindings.xml")
for script in ElementTree.parse("embeds.xml").getroot():
    assert script.get("file").replace("\\", "/") in files, script.get("file")
version = next(line.split()[-1] for line in toc.read_text().splitlines() if line.startswith("## Version:"))
out = Path("dist") / ("DaddyPower-" + version + ".zip")
out.parent.mkdir(exist_ok=True)
with ZipFile(out, "w", ZIP_DEFLATED) as archive:
    for name in files:
        archive.write(name, "DaddyPower/" + name)
with ZipFile(out) as archive:
    assert archive.testzip() is None
    for name in files:
        assert archive.read("DaddyPower/" + name) == Path(name).read_bytes()
print(out, out.stat().st_size, "bytes,", len(files), "files")
