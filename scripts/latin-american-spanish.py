#!/usr/bin/env python3
"""Writes Pay Day's Latin American Spanish (es-419) from its Spanish: the same
texts, with the words Latin America uses. A quote is a cotización there and a
presupuesto in Spain, and the title on a page has to be the country's own word.

Run it after any Spanish text or any new key: `python3 scripts/latin-american-spanish.py`.
It rewrites es-419 as a whole, so a wording that belongs to Latin America alone
goes into WHOLE or OPENING here, never into the catalog by hand.
"""
import copy
import json
import pathlib
import re
import sys

CATALOG = pathlib.Path(__file__).resolve().parent.parent / "Resources/Localizable.xcstrings"

WORDS = [
    (r"\bAñade\b", "Agrega"),
    (r"\bañade\b", "agrega"),
    (r"\bAñádelos\b", "Agrégalos"),
    (r"\bAñadir\b", "Agregar"),
    (r"\bañadir\b", "agregar"),
    (r"\bAñadido\b", "Agregado"),
    (r"\bañadido\b", "agregado"),
    (r"\ben Ajustes\b", "en Configuración"),
    (r"^Ajustes$", "Configuración"),
    ("los ajustes de tu Apple ID", "la configuración de tu Apple ID"),
    ("se rellena sola", "se llena sola"),
    ("hazle una foto", "tómale una foto"),
    ("hasta que pulsas", "hasta que tocas"),
    ("los autónomos", "los trabajadores independientes"),
    ("tu app de banca", "la app de tu banco"),
    (r"\bPacks\b", "Paquetes"),
    (r"\bpacks\b", "paquetes"),
    ("contacta con soporte", "contacta a soporte"),
    ("Algo ha salido mal", "Algo salió mal"),
    ("no se ha completado", "no se completó"),
    ("No se ha cobrado", "No se cobró"),
    ("no ha podido verificar", "no pudo verificar"),
    ("ha caducado", "venció"),
    ("Llámale antes", "Llámalo antes"),
    (r"a Hacienda\b", "al fisco"),
    ("Reforma de", "Remodelación de"),
    ("Suelo de", "Piso de"),
    (r", colocado\b", ", instalado"),
    (r", colocados\b", ", instalados"),
    ("Montaje de", "Instalación de"),
    ("Encimera de", "Cubierta de"),
    ("si se ha modificado", "si se modificó"),
    ("Desmontaje y retirada", "Desmontaje y retiro"),
]

WHOLE = {
    "Create an estimate to send a quote. Convert it to an invoice when it's accepted.": "Crea una cotización para enviársela a tu cliente y conviértela en factura cuando la acepte.",
    "Create estimate": "Crear cotización",
    "Estimates": "Cotizaciones",
    "New Estimate": "Nueva cotización",
    "No estimates yet": "Aún no hay cotizaciones",
    "Unlimited invoices & estimates, your logo, any currency": "Facturas y cotizaciones ilimitadas, tu logo, cualquier moneda",
    "Your recent invoices and estimates will show up here.": "Aquí aparecerán tus facturas y cotizaciones recientes.",
    "documentType.estimate": "Cotización",
    "Pay Day: estimates, invoices and receipts as a PDF, made on iPhone and iPad.": "Pay Day: cotizaciones, facturas y recibos en PDF, hechos en el iPhone y el iPad.",
    "Estimates, invoices and receipts that look as good as your work.": "Cotizaciones, facturas y recibos a la altura de tu trabajo.",
    "Draw it once or take a picture of it. It then stands on every estimate, invoice and receipt.": "Dibújala una vez o tómale una foto. Aparecerá en cada cotización, factura y recibo.",
    "Sign your estimates and invoices with your own signature or seal, and leave out the line that names Pay Day.": "Firma tus cotizaciones y facturas con tu propia firma o sello y quita la línea que menciona Pay Day.",
    "Write estimates, invoices and receipts, and send them as a PDF or a picture.": "Crea cotizaciones, facturas y recibos y envíalos en PDF o como imagen.",
    "Write receipts, invoices and estimates, and send them as a PDF or a picture.": "Crea recibos, facturas y cotizaciones y envíalos en PDF o como imagen.",
    "Turn an estimate into an invoice or a receipt in one press": "Convierte una cotización en factura o recibo con un toque",
    "Write an Estimate": "Crear una cotización",
    "Write a receipt when a client has paid. A finished invoice or estimate becomes one in one press.": "Crea un recibo cuando un cliente haya pagado. Una factura o una cotización terminada se convierte en recibo con un toque.",
    "documentStatus.accepted": "Aceptada",
    "documentStatus.declined": "Rechazada",
    "documentStatus.sent.quote": "Enviada",
    "Mark Accepted": "Marcar como aceptada",
    "Mark Declined": "Marcar como rechazada",
    "Mark Sent": "Marcar como enviada",
    "Accepted by the client: date and signature": "Aceptada por el cliente: fecha y firma",
    "Delivery note": "Nota de entrega",
    "Direct debit": "Débito automático",
    "Collected by direct debit": "Cobrado por débito automático",
    "Valid until": "Válida hasta",
    "Phasing in": "En implementación",
}

OPENING = {
    "This goes on every estimate and invoice you send.": "Esto aparece en cada cotización y factura que envías. Solo hacen falta el nombre y el país; agrega tu logo y lo demás cuando quieras en Configuración.",
}

EUROPEAN = r"presupuest|\b[Aa]ñad|Ajustes|\bpacks?\b"


def whole_texts(strings):
    """The texts written for Latin America by hand, by the key they belong to."""
    texts = dict(WHOLE)
    for opening, text in OPENING.items():
        keys = [key for key in strings if key.startswith(opening)]
        if len(keys) != 1:
            sys.exit(f"{len(keys)} keys start with: {opening}")
        texts[keys[0]] = text
    missing = [key for key in texts if key not in strings]
    if missing:
        sys.exit(f"no such keys: {missing}")
    return texts


def swap_words(node):
    """Puts Latin America's words into every text below a catalog entry."""
    for key, value in node.items():
        if isinstance(value, dict):
            swap_words(value)
        elif key == "value":
            for pattern, word in WORDS:
                node[key] = re.sub(pattern, word, node[key])


def with_latin_american(localizations, text):
    """One entry's languages with es-419 right after es, written anew."""
    if text is None:
        entry = copy.deepcopy(localizations["es"])
        swap_words(entry)
    else:
        entry = {"stringUnit": {"state": "translated", "value": text}}
    ordered = {}
    for language, value in localizations.items():
        if language == "es-419":
            continue
        ordered[language] = value
        if language == "es":
            ordered["es-419"] = entry
    return ordered


def main():
    document = json.loads(CATALOG.read_text(encoding="utf8"))
    strings = document["strings"]
    texts = whole_texts(strings)
    different, european = 0, []
    for key, entry in strings.items():
        entry["localizations"] = with_latin_american(entry["localizations"], texts.get(key))
        latin = entry["localizations"]["es-419"]
        different += latin != entry["localizations"]["es"]
        if re.search(EUROPEAN, json.dumps(latin, ensure_ascii=False)):
            european.append(key)
    CATALOG.write_text(json.dumps(document, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n", encoding="utf8")
    print(f"{len(strings)} texts, {different} differ from Spain's")
    for key in european:
        print(f"still Spain's words: {key}")
    sys.exit(1 if european else 0)


if __name__ == "__main__":
    main()
