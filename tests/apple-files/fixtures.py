"""Generate small, fully synthetic document and archive fixtures using the standard library."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
import struct
import sys

root = Path(sys.argv[1])
root.mkdir(exist_ok=True, parents=True)
(root / "notes.md").write_text("# 雪と風\n\n第二段。", encoding="utf-8")
(root / "samples.csv").write_text("site,count\r\nKyoto,18\r\n", encoding="utf-8-sig")
(root / "names.tsv").write_text("名\t色\n梅\t紅", encoding="utf-16")
(root / "wide.txt").write_text("月亮", encoding="utf-32")
(root / "page.html").write_text("<head><title>Hide</title></head><body><article><h1>Heading</h1>"
                                "<p>Light &amp; shadow</p><script>Ignore this.</script></article></body>")
(root / "long.txt").write_text("世界🙂" * 100000, encoding="utf-8")
(root / "styled.rtf").write_text(r"{\rtf1\ansi\deff0{\fonttbl{\f0 Helvetica;}}\f0 Test {\b text}.}")
(root / "binary.txt").write_bytes(b"fixture\x00\x01\x02")
(root / "empty.txt").write_bytes(b"")
(root / "link.txt").symlink_to(root / "notes.md")
(root / "payload.exe").write_text("unknown")
(root / "locked.pdf").write_bytes(b"invalid pdf")
with (root / "large.pdf").open("wb") as f:
    f.truncate(32 * 1024 * 1024 + 1)


def build(name, entries, method=ZIP_DEFLATED):
    with ZipFile(root / name, "w", compression=method) as package:
        for path, text in entries.items():
            package.writestr(path, text)


def link(target, identity):
    return f'<Relationship Id="{identity}" Target="{target}"/>'


doc = ('<w:document xmlns:w="urn:word"><w:body>'
       '<w:p><w:r><w:t>Project </w:t></w:r><w:r><w:t>Orchid</w:t></w:r></w:p>'
       '<w:p><w:r><w:t>预算</w:t><w:tab/><w:t>42</w:t></w:r></w:p>'
       '<w:r><w:rPr><w:vanish/></w:rPr><w:t>Hidden</w:t></w:r><w:del><w:r><w:t>Do not show</w:t></w:r></w:del>'
       '</w:body></w:document>')
build("memo.docx", {"word/document.xml": doc, "word/comments.xml": "<ignored/>"})
build("stored.docx", {"word/document.xml": doc}, ZIP_STORED)
build("overflow.docx", {"word/document.xml": '<p><t>' + '雪' * 40000 + '</t></p>'})
build("nested.docx", {"word/document.xml": '<p>' * 150 + '<t>ok</t>' + '</p>' * 150})
build("entity.docx", {"word/document.xml": '<!DOCTYPE p [<!ENTITY content "private">]><p><t>&content;</t></p>'})
build("escape.docx", {"word/document.xml": doc, "../x.xml": "ignored"})
build("missing.docx", {"test.xml": "<p/>"})
build("invalid.docx", {"word/document.xml": "<p><t>Text</bad>"})
for name, field, value in [
    ("encrypted.docx", 8, 1),
    ("badcrc.docx", 16, 0),
    ("badsize.docx", 24, 32 * 1024 * 1024),
    ("badpos.docx", 42, 0xffffffff),
]:
    data = bytearray((root / "memo.docx").read_bytes())
    central = data.index(b"PK\x01\x02")
    struct.pack_into("<H" if field == 8 else "<I", data, central + field, value)
    (root / name).write_bytes(data)
(root / "truncated.docx").write_bytes((root / "memo.docx").read_bytes()[:-15])

relationships = '<Relationships>' + link("worksheets/sheet3.xml", "r3") + link("/xl/worksheets/sheet1.xml", "r1") + '</Relationships>'
workbook = ('<workbook xmlns:r="urn:test"><sheets><sheet name="Sales" r:id="r3"/>'
            '<sheet name="Notes" r:id="r1"/><sheet name="Private" r:id="missing" state="veryHidden"/>'
            '</sheets></workbook>')
sheet = ('<worksheet><cols><col min="3" max="3" hidden="1"/></cols><sheetData>'
         '<row><c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>Count</t></is></c>'
         '<c r="C1" t="inlineStr"><is><t>Private</t></is></c></row>'
         '<row><c r="A2" t="s"><v>1</v></c><c r="B2"><f>3*14</f><v>42</v></c></row>'
         '<row hidden="true"><c r="A3"><v>Private</v></c></row>'
         '</sheetData></worksheet>')
notes = ('<worksheet><sheetData><row><c r="A1" t="b"><v>1</v></c>'
         '<c r="C1"><f>SUM(A1:B1)</f></c></row></sheetData></worksheet>')
book = {
    "xl/_rels/workbook.xml.rels": relationships,
    "xl/workbook.xml": workbook,
    "xl/worksheets/sheet1.xml": notes,
    "xl/worksheets/sheet3.xml": sheet,
    "xl/sharedStrings.xml": '<sst><si><t>City</t></si><si><r><t>京</t></r><r><t>都</t></r><rPh><t>hidden phonetics</t></rPh></si></sst>'
}
build("sheet.xlsx", book)
build("badindex.xlsx", {**book, "xl/worksheets/sheet3.xml": sheet.replace("<v>1</v>", "<v>999</v>")})
build("external.xlsx", {**book, "xl/_rels/workbook.xml.rels": relationships.replace('Id="r3"', 'Id="r3" TargetMode="External"')})

presentation = ('<p:presentation xmlns:p="urn:slides" xmlns:r="urn:test"><p:sldIdLst>'
                '<p:sldId id="12" r:id="two"/><p:sldId id="11" r:id="one"/>'
                '</p:sldIdLst></p:presentation>')
build("slides.pptx", {
    "ppt/presentation.xml": presentation,
    "ppt/_rels/presentation.xml.rels": '<Relationships>' + link("slides/slide1.xml", "one") + link("slides/slide2.xml", "two") + '</Relationships>',
    "ppt/slides/slide1.xml": '<p:sld xmlns:p="urn:slides" xmlns:a="urn:draw"><a:p><a:r><a:t>Second</a:t></a:r></a:p></p:sld>',
    "ppt/slides/slide2.xml": '<p:sld xmlns:p="urn:slides" xmlns:a="urn:draw"><a:p><a:r><a:t>First</a:t></a:r><a:br/><a:r><a:t>Line</a:t></a:r></a:p></p:sld>'
})

for encoding, sample in [
    ("gb18030", "仓库,货物\r\n上海,银杏\r\n"),
    ("shift_jis", "支店,件数\r\n東京,りんご\r\n"),
    ("big5", "倉庫,產品\r\n臺北,咖啡\r\n")
]:
    (root / (encoding + ".csv")).write_bytes(sample.encode(encoding))

odf = ('<office:document-content xmlns:office="urn:office" xmlns:text="urn:text" xmlns:table="urn:table">'
       '<office:body><text:p>One<text:s text:c="2"/><text:span>day</text:span></text:p>'
       '<office:annotation><text:p>hidden</text:p></office:annotation>'
       '<table:table-row><table:table-cell><text:p>Kyoto</text:p></table:table-cell>'
       '<table:table-cell><text:p>42</text:p></table:table-cell></table:table-row>'
       '</office:body></office:document-content>')
for ext in ("odt", "odp", "ods"):
    build("report." + ext, {"content.xml": odf})
