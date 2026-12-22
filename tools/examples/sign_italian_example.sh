#!/usr/bin/env bash
# Signs the Italian example invoice (it.xml) the way Italian businesses do (CAdES-BES, `.xml.p7m`) with a certificate
# made up on the spot, and writes it to Resources/Examples/it.xml.p7m. The keys are thrown away with the folder they
# were made in: nobody can sign anything else in this made-up name.
#
# Usage: tools/examples/sign_italian_example.sh     (after changing it.xml; needs OpenSSL 3)
set -euo pipefail
cd "$(dirname "$0")"
openssl="${OPENSSL:-/opt/homebrew/bin/openssl}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

"$openssl" req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -utf8 \
  -subj "/C=IT/O=Autorità di esempio/CN=Firma di esempio CA" -keyout "$work/ca.key" -out "$work/ca.pem" 2>/dev/null
"$openssl" req -newkey rsa:2048 -nodes -sha256 -utf8 \
  -subj "/C=IT/O=Falegnameria Colombo S.r.l./GN=Marco/SN=Colombo/CN=Marco Colombo" -keyout "$work/signer.key" -out "$work/signer.csr" 2>/dev/null
printf 'keyUsage=critical,nonRepudiation\nsubjectKeyIdentifier=hash\n' > "$work/signer.ext"
"$openssl" x509 -req -sha256 -days 7300 -in "$work/signer.csr" -CA "$work/ca.pem" -CAkey "$work/ca.key" -CAcreateserial \
  -extfile "$work/signer.ext" -out "$work/signer.pem" 2>/dev/null
"$openssl" cms -sign -binary -nodetach -cades -md sha256 -in it.xml -signer "$work/signer.pem" -inkey "$work/signer.key" \
  -outform DER -out ../../Resources/Examples/it.xml.p7m
"$openssl" cms -verify -noverify -binary -inform DER -in ../../Resources/Examples/it.xml.p7m -out "$work/back.xml" 2>/dev/null
cmp it.xml "$work/back.xml"
echo "signed: $(wc -c < ../../Resources/Examples/it.xml.p7m | tr -d ' ') bytes"
