#!/usr/bin/env bash
# Uploads the secrets a full (notarized) release needs to the GitHub repository, in one go.
#
#   Scripts/set-release-secrets.sh <DeveloperID.p12> <AuthKey_KEYID.p8> <issuer-id>
#
#   DeveloperID.p12   Your "Developer ID Application" certificate with its private key, exported from
#                     Keychain Access (right-click › Export…). You're asked for its password here; it's
#                     read without echo and only sent to GitHub.
#   AuthKey_*.p8      An App Store Connect API key with the Developer role (App Store Connect › Users and
#                     Access › Integrations). The key ID comes from the file name.
#   issuer-id         The issuer ID shown on that same page.
#
# Needs the GitHub CLI signed in with access to the repository. Afterwards, push a tag v<VERSION>.
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -eq 3 ] || { sed -n '2,14p' "$0"; exit 1; }
p12="$1" p8="$2" issuer="$3"
[ -f "$p12" ] || { echo "No such file: $p12" >&2; exit 1; }
[ -f "$p8" ] || { echo "No such file: $p8" >&2; exit 1; }
key_id="$(basename "$p8" .p8)"
key_id="${key_id#AuthKey_}"
repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"

read -r -s -p "Password of $(basename "$p12"): " p12_password
echo
# The password goes to openssl through the environment, never as an argument.
export P12_PASSWORD="$p12_password"
openssl pkcs12 -in "$p12" -passin env:P12_PASSWORD -nokeys -legacy 2>/dev/null | grep -q "Developer ID Application" \
  || openssl pkcs12 -in "$p12" -passin env:P12_PASSWORD -nokeys 2>/dev/null | grep -q "Developer ID Application" \
  || { echo "That .p12 doesn't open with this password, or holds no Developer ID Application certificate." >&2; exit 1; }
unset P12_PASSWORD

base64 < "$p12" | gh secret set DEVELOPER_ID_P12_BASE64 --repo "$repo"
printf '%s' "$p12_password" | gh secret set DEVELOPER_ID_P12_PASSWORD --repo "$repo"
unset p12_password
base64 < "$p8" | gh secret set NOTARY_KEY_P8_BASE64 --repo "$repo"
printf '%s' "$key_id" | gh secret set NOTARY_KEY_ID --repo "$repo"
printf '%s' "$issuer" | gh secret set NOTARY_ISSUER_ID --repo "$repo"

version="$(tr -d '[:space:]' < VERSION)"
echo "Secrets set on $repo. Release with: git tag v$version && git push origin v$version"
