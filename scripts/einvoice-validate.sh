#!/usr/bin/env bash
set -euo pipefail

VALIDATOR_VERSION="1.6.3"
VALIDATOR_SHA256="799e64befca97d4080e03608c80b85dd5a5ecc5f4ae4f35d1116ec2855b9a7c9"
CONFIG_TAG="v2026-08-31"
CONFIG_ZIP="xrechnung-3.0.2-validator-configuration-2026-08-31.zip"
CONFIG_SHA256="2530cd107c414511c5d0462ec10f886910395abfca820db82e83d70bf01221a8"

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
kosit_dir="${KOSIT_HOME:-$HOME/.local/share/kosit}"
jar="$kosit_dir/validator-$VALIDATOR_VERSION-standalone.jar"
config="$kosit_dir/xrechnung-3.0.2"
java_bin="${JAVA_BIN:-}"
if [[ -z "$java_bin" ]]; then
  for candidate in /opt/homebrew/opt/openjdk/bin/java /usr/lib/jvm/default/bin/java "$(command -v java || true)"; do
    if [[ -n "$candidate" && -x "$candidate" ]] && "$candidate" -version >/dev/null 2>&1; then java_bin="$candidate"; break; fi
  done
fi
[[ -n "$java_bin" ]] || { echo "einvoice-validate: no Java runtime (brew install openjdk, or set JAVA_BIN)" >&2; exit 2; }

verify() { echo "$2  $1" | shasum -a 256 -c --status || { echo "einvoice-validate: checksum mismatch for $1" >&2; exit 2; }; }

if [[ ! -f "$jar" || ! -f "$config/scenarios.xml" ]]; then
  mkdir -p "$kosit_dir/download"
  gh release download "v$VALIDATOR_VERSION" -R itplr-kosit/validator -p "validator-$VALIDATOR_VERSION-standalone.jar" -D "$kosit_dir/download" --clobber
  gh release download "$CONFIG_TAG" -R itplr-kosit/validator-configuration-xrechnung -p "$CONFIG_ZIP" -D "$kosit_dir/download" --clobber
  verify "$kosit_dir/download/validator-$VALIDATOR_VERSION-standalone.jar" "$VALIDATOR_SHA256"
  verify "$kosit_dir/download/$CONFIG_ZIP" "$CONFIG_SHA256"
  mv "$kosit_dir/download/validator-$VALIDATOR_VERSION-standalone.jar" "$jar"
  rm -rf "$config" && mkdir -p "$config" && unzip -q "$kosit_dir/download/$CONFIG_ZIP" -d "$config"
  rm -rf "$kosit_dir/download"
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/payday-einvoice.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/samples" "$work/reports"

PAYDAY_EINVOICE_SAMPLES="$work/samples" swift test --package-path "$app_dir/Core/PayDayCore" \
  --filter "EInvoiceSampleExportTests" >"$work/swift-test.log" 2>&1 || { tail -40 "$work/swift-test.log"; exit 1; }
if [[ -n "${PAYDAY_EINVOICE_EXTRA:-}" ]]; then cp "$PAYDAY_EINVOICE_EXTRA"/*.xml "$work/samples/"; fi

count=$(find "$work/samples" -name '*.xml' | wc -l | tr -d ' ')
[[ "$count" -gt 0 ]] || { echo "einvoice-validate: no samples were written" >&2; exit 1; }

set +e
"$java_bin" -jar "$jar" -s "$config/scenarios.xml" -r "$config" -o "$work/reports" "$work/samples"/*.xml >"$work/validator.log" 2>&1
set -e

error_rules() {
  [[ -f "$1" ]] || return 0
  { grep -o '<rep:message[^>]*level="error"[^>]*code="[^"]*"' "$1" || true; } | sed -E 's/.*code="([^"]*)"/\1/' | sort -u | tr '\n' ' '
}

failed=0
for sample in "$work/samples"/*.xml; do
  name="$(basename "$sample" .xml)"
  report="$work/reports/$name-report.xml"
  kosit_rules="$(error_rules "$report")"
  accepted=false
  if [[ -f "$report" ]] && grep -q '<rep:accept' "$report"; then accepted=true; fi
  if [[ "$name" == refused-* ]]; then
    app_rules="$(sort -u "$work/samples/$name.rules" | tr '\n' ' ')"
    if [[ -z "$app_rules" && "$accepted" == true ]]; then
      echo "allowed   $name"
    elif [[ "$accepted" == false && -n "$app_rules" && "$app_rules" == "$kosit_rules" ]]; then
      echo "refused   $name [$app_rules]"
    else
      failed=$((failed + 1))
      echo "MISMATCH  $name app [$app_rules] kosit [$kosit_rules] accepted=$accepted"
    fi
  elif [[ "$accepted" == true ]]; then
    echo "accepted  $name"
  else
    failed=$((failed + 1))
    echo "REJECTED  $name [$kosit_rules]"
  fi
done
echo "einvoice-validate: $((count - failed)) of $count agree with KoSIT $VALIDATOR_VERSION and XRechnung 3.0.2 ($CONFIG_TAG)"
[[ "$failed" -eq 0 ]]
