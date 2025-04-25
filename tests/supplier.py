"""Loopback-only SOAP 1.1 development partner. Uses the fictional fixture barcode."""

from http.server import BaseHTTPRequestHandler, HTTPServer
from xml.etree import ElementTree as ET

SOAP = "http://schemas.xmlsoap.org/soap/envelope/"
NS = "urn:shelfcheck:supplier:v1"


class Partner(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers["Content-Length"])
        if length > 65536:
            self.send_error(413)
            return
        root = ET.fromstring(self.rfile.read(length))
        body = root.find("{" + SOAP + "}Body")[0]
        if body.tag == "{" + NS + "}Catalogue":
            reply = '<CatalogueResponse><Offer barcode="DEMO101" packs="30" price="16.75"/></CatalogueResponse>'
        elif (
            body.tag == "{" + NS + "}Order"
            and body.find("{" + NS + "}Reference") is not None
            and body.find("{" + NS + "}Line") is not None
        ):
            reply = '<OrderResponse accepted="true"/>'
        else:
            self.send_error(400)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/xml")
        self.end_headers()
        self.wfile.write(
            f'<s:Envelope xmlns:s="{SOAP}" xmlns="{NS}"><s:Body>{reply}</s:Body></s:Envelope>'.encode()
        )


HTTPServer(("127.0.0.1", 5199), Partner).serve_forever()
