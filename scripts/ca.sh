# Uso: . ca.sh   Junta a CA local às públicas para curl, git, Go e Java. Não altera a imagem.
payin_ca="${CI_SERVER_TLS_CA_FILE:?runner sem CA do GitLab}"
for f in /etc/ssl/certs/ca-certificates.crt /etc/ssl/cert.pem; do [ -f "$f" ] && break; done
cat "$f" "$payin_ca" > /tmp/payin-ca-bundle.crt
export SSL_CERT_FILE=/tmp/payin-ca-bundle.crt CURL_CA_BUNDLE=/tmp/payin-ca-bundle.crt GIT_SSL_CAINFO=/tmp/payin-ca-bundle.crt
if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/keytool" ]; then
  cp "$JAVA_HOME/lib/security/cacerts" /tmp/payin-cacerts; chmod u+w /tmp/payin-cacerts
  # O arquivo do runner traz a cadeia inteira, e o keytool só lê o primeiro certificado.
  awk '/BEGIN CERT/{n++} {print > ("/tmp/payin-ca-" n ".pem")}' "$payin_ca"
  for c in /tmp/payin-ca-[0-9]*.pem; do
    "$JAVA_HOME/bin/keytool" -importcert -noprompt -keystore /tmp/payin-cacerts -storepass changeit \
      -alias "$(basename "$c")" -file "$c" >/dev/null 2>&1
  done
  export JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=/tmp/payin-cacerts -Djavax.net.ssl.trustStorePassword=changeit"
fi
