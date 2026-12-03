"""Parse the XML documents produced by Gradle without document type declarations."""

from pathlib import Path
from xml.etree.ElementTree import Element, ParseError, TreeBuilder, XMLParser


class NoDoctypeTreeBuilder(TreeBuilder):
    def doctype(self, name: str, public_id: str | None, system_id: str | None) -> None:
        raise ParseError("XML document type declarations are not allowed")


def read_xml_document(path: Path) -> Element:
    parser = XMLParser(target=NoDoctypeTreeBuilder())
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(64 * 1024), b""):
            parser.feed(chunk)
    return parser.close()
