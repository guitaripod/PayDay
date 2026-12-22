#!/usr/bin/env python3
"""Writes the files Pay Day's store pictures open: an e-mail in every language, and where the pictures lead with files a
contract signed by two people, an order as XML and the code of the invoice they show. The words are in files.json.

The signatures are made with certificates made up on the spot, whose keys are thrown away with the folder they were in.

Usage: tools/demo/make_files.py OUT_DIR [LOCALE ...]     (needs OpenSSL 3 and swift)
Writes OUT_DIR/<locale>/ and OUT_DIR/<locale>/names.json, which says which file is which.
"""
import email.message
import email.policy
import json
import os
import subprocess
import sys
import tempfile
import unicodedata
import xml.etree.ElementTree

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(os.path.dirname(HERE))
OPENSSL = os.environ.get("OPENSSL", "/opt/homebrew/bin/openssl")


def openssl(*arguments):
    subprocess.run([OPENSSL, *arguments], check=True, capture_output=True)


def signer(work, index, name, organization, country):
    """A person's key and certificate from the made-up authority in `work`."""
    given, family = name.rsplit(" ", 1)
    subject = f"/C={country}" + (f"/O={organization}" if organization else "") + f"/GN={given}/SN={family}/CN={name}"
    key, request, certificate = (os.path.join(work, f"{index}.{kind}") for kind in ("key", "csr", "pem"))
    openssl("req", "-newkey", "rsa:2048", "-nodes", "-sha256", "-utf8", "-subj", subject, "-keyout", key, "-out", request)
    extensions = os.path.join(work, "signer.ext")
    with open(extensions, "w", encoding="utf8") as file:
        file.write("keyUsage=critical,nonRepudiation\nsubjectKeyIdentifier=hash\n")
    openssl("x509", "-req", "-sha256", "-days", "1095", "-in", request, "-CA", os.path.join(work, "ca.pem"),
            "-CAkey", os.path.join(work, "ca.key"), "-CAcreateserial", "-extfile", extensions, "-out", certificate)
    return certificate, key


def signed(path, contract, work):
    """Signs the file at `path` as every signer of the contract, the way Italian businesses do (CAdES, `.p7m`)."""
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "3650", "-utf8",
            "-subj", f"/C={contract['country']}/O={contract['authority']}/CN={contract['authority']}",
            "-keyout", os.path.join(work, "ca.key"), "-out", os.path.join(work, "ca.pem"))
    people = []
    for index, (name, organization) in enumerate(contract["signers"]):
        certificate, key = signer(work, index, name, organization, contract["country"])
        people += ["-signer", certificate, "-inkey", key]
    openssl("cms", "-sign", "-binary", "-nodetach", "-cades", "-md", "sha256", "-in", path, *people, "-outform", "DER", "-out", path + ".p7m")
    return path + ".p7m"


def contract_pdf(contract, path):
    with tempfile.NamedTemporaryFile("w", suffix=".json", encoding="utf8") as file:
        json.dump(contract, file, ensure_ascii=False)
        file.flush()
        subprocess.run(["swift", os.path.join(HERE, "contract.swift"), file.name, path], check=True)


def address(name, role, host):
    """A made-up address: the first name where Latin letters spell it, else what the person is to the business."""
    letters = unicodedata.normalize("NFKD", name.split()[0]).encode("ascii", "ignore").decode().lower()
    return f"{name} <{letters or role}@{host}>"


def message(mail, contract):
    """The e-mail with both attachments: the contract as given, and an XML file that is only named here."""
    text = email.message.EmailMessage(policy=email.policy.SMTP)
    host = mail.get("host", "mail.example")
    text["From"], text["To"] = address(mail["from"], "client", host), address(mail["to"], "hello", host)
    text["Subject"] = mail["subject"]
    text["Date"] = "Mon, 21 Dec 2026 09:12:00 +0100"
    text.set_content(mail["body"])
    text.add_attachment(contract, maintype="application", subtype="octet-stream", filename=mail["contract"])
    text.add_attachment(b"<Invoice/>", maintype="application", subtype="xml", filename=mail["invoice"])
    return bytes(text)


def order_xml(order):
    tag, (name, street, city, postcode) = order["tags"], order["buyer"]
    root = xml.etree.ElementTree.Element(tag["root"])

    def add(parent, key, value=None):
        element = xml.etree.ElementTree.SubElement(parent, tag[key])
        element.text = value
        return element

    head, buyer = add(root, "head"), add(root, "buyer")
    for key, value in (("number", "4417"), ("date", "2026-12-21"), ("currency", order["currency"])):
        add(head, key, value)
    add(buyer, "name", name)
    address = add(buyer, "address")
    for key, value in (("street", street), ("city", city), ("postcode", postcode)):
        add(address, key, value)
    lines = add(root, "lines")
    for item, quantity, price in order["items"]:
        line = add(lines, "line")
        for key, value in (("item", item), ("quantity", quantity), ("price", price)):
            add(line, key, value)
    add(root, "total", f"{sum(float(quantity) * float(price) for _, quantity, price in order['items']):.2f}")
    xml.etree.ElementTree.indent(root)
    return '<?xml version="1.0" encoding="UTF-8"?>\n' + xml.etree.ElementTree.tostring(root, encoding="unicode") + "\n"


def received_code(path):
    """The code of the invoice the app shows as received, with the dates the app fills in."""
    with open(os.path.join(APP, path), encoding="utf8") as file:
        code = file.read()
    for name, value in {"issued": "2026-12-20", "due": "2027-01-19", "delivered": "2026-12-16", "year": "2026"}.items():
        code = code.replace("{{" + name + "}}", value)
    return code


def write(locale, texts, out):
    folder = os.path.join(out, locale)
    os.makedirs(folder, exist_ok=True)
    names, contract = {}, b"%PDF-1.4\n%%EOF\n"
    if "contract" in texts:
        pdf = os.path.join(folder, texts["contract"]["file"])
        contract_pdf(texts["contract"], pdf)
        with tempfile.TemporaryDirectory() as work:
            names["contract"] = os.path.basename(signed(pdf, texts["contract"], work))
        with open(pdf + ".p7m", "rb") as file:
            contract = file.read()
    if "order" in texts:
        names["order"] = texts["order"]["file"]
        with open(os.path.join(folder, names["order"]), "w", encoding="utf8") as file:
            file.write(order_xml(texts["order"]))
    if "received" in texts:
        names["received"] = texts["received"]["name"]
        with open(os.path.join(folder, names["received"]), "w", encoding="utf8") as file:
            file.write(received_code(texts["received"]["file"]))
    names["mail"] = texts["mail"]["file"]
    with open(os.path.join(folder, names["mail"]), "wb") as file:
        file.write(message(texts["mail"], contract))
    with open(os.path.join(folder, "names.json"), "w", encoding="utf8") as file:
        json.dump(names, file, ensure_ascii=False)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    with open(os.path.join(HERE, "files.json"), encoding="utf8") as file:
        texts = json.load(file)
    for locale in sys.argv[2:] or list(texts):
        write(locale, texts[locale], sys.argv[1])
        print(locale)


if __name__ == "__main__":
    main()
