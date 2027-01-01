#!/bin/sh
# Create and trust a local macOS code signing certificate so Accessibility
# permission survives rebuilds of Voice.app on this Mac.
set -eu

name="${1:-BixBD Voice Dev}"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$name\""; then
    echo "Signing identity already ready: $name"
    exit 0
fi

tmp=$(mktemp -d)
chmod 700 "$tmp"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[dn]
CN = $name

[v3_codesign]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

pass=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
    -days 3650 -config "$tmp/cert.cnf" 2>/dev/null
/usr/bin/openssl pkcs12 -export \
    -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/identity.p12" -passout "pass:$pass"

security import "$tmp/identity.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "Approve the macOS Keychain prompt to trust \"$name\" for code signing..."
security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$tmp/cert.pem"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$name\""; then
    echo "Ready: $name"
    echo "Run ./build.sh to sign Voice.app with it (Accessibility permission will persist across rebuilds)."
else
    echo "Certificate imported, but not yet trusted for code signing. Trust \"$name\" in Keychain Access and re-run ./build.sh." >&2
    exit 1
fi
