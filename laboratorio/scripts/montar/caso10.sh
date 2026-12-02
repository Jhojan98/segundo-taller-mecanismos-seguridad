#!/usr/bin/env bash
# =============================================================================
#  CASO 10 · Mensajería XMPP: interceptación y errores de TLS
# =============================================================================
#  Compara un servidor XMPP con certificado vencido y otro endurecido, envía un
#  mensaje real, muestra el texto en claro cuando no hay STARTTLS y simula un
#  intermediario con un certificado de atacante.
# =============================================================================
set -euo pipefail
. /scripts/montar/_comun.sh

INSEC=172.28.50.30
SEC=172.28.50.31
SPID=""

banner "CASO 10 · XMPP, TLS y cifrado de extremo a extremo"
nota "Servidor débil: $INSEC:5222 · Servidor endurecido: $SEC:5222"
nota "El intermediario se ejecuta en el propio analista ($ANALISTA:8443)."
preparar_evidencia CU10
comando tcpdump
comando tshark
comando openssl
archivo /scripts/xmpp_session.py
archivo /certs/ca.crt

trap 'detener_captura; if [ -n "${SPID:-}" ]; then kill "$SPID" 2>/dev/null || true; fi' EXIT INT TERM

paso "0/7 · Comprobar que los servidores XMPP están en escucha"
for i in $(seq 1 15); do
	if puerto_abierto "$INSEC" 5222 && puerto_abierto "$SEC" 5222; then
		break
	fi
	nota "  esperando a Prosody ($i/15)..."
	sleep 1
done
if ! puerto_abierto "$INSEC" 5222 || ! puerto_abierto "$SEC" 5222; then
	echo "ERROR: los servidores XMPP no responden. Ejecute 'montar.sh up' y revise los contenedores."
	exit 1
fi
pausa

paso "1/7 · STARTTLS contra el servidor con certificado vencido"
iniciar_captura "$EVID/01_insecure.pcap" "host $INSEC and tcp port 5222"
printf '' | timeout 12 openssl s_client -connect "$INSEC:5222" -starttls xmpp \
	-name lab.local -servername lab.local -showcerts \
	>"$EVID/01_insecure_sclient.txt" 2>&1 || true
sleep 1
detener_captura
grep -E 'subject=|issuer=|Verify return code|Verification' \
	"$EVID/01_insecure_sclient.txt" | head -6 | sed 's/^/  /' || true

paso "2/7 · STARTTLS contra el servidor endurecido (CA del laboratorio)"
iniciar_captura "$EVID/02_secure.pcap" "host $SEC and tcp port 5222"
printf '' | timeout 12 openssl s_client -connect "$SEC:5222" -starttls xmpp \
	-name lab.local -servername lab.local -CAfile /certs/ca.crt \
	-verify_return_error -showcerts >"$EVID/02_secure_sclient.txt" 2>&1 || true
sleep 1
detener_captura
grep -E 'subject=|issuer=|Verify return code|Verification' \
	"$EVID/02_secure_sclient.txt" | head -6 | sed 's/^/  /' || true

paso "3/7 · Mensaje XMPP real entre alice y bob"
iniciar_captura "$EVID/03_message.pcap" "host $INSEC and tcp port 5222"
python3 /scripts/xmpp_session.py --role receiver --jid bob@lab.local --password bob123 \
	--server "$INSEC" --port 5222 --insecure --wait 14 \
	>"$EVID/03_receptor.txt" 2>&1 &
RPID=$!
sleep 4
python3 /scripts/xmpp_session.py --role sender --jid alice@lab.local --password alice123 \
	--recipient bob@lab.local --message "HOLA-BOB-MENSAJE-CONFIDENCIAL-2026" \
	--server "$INSEC" --port 5222 --insecure >"$EVID/03_emisor.txt" 2>&1 || true
wait "$RPID" || true
sleep 1
detener_captura
nota "Mensaje enviado: HOLA-BOB-MENSAJE-CONFIDENCIAL-2026"

paso "4/7 · Comparación de versiones TLS"
: >"$EVID/04_tls_versions.txt"
for v in tls1 tls1_1 tls1_2 tls1_3; do
	{
		echo "===== DÉBIL $v ====="
		if [ "$v" = "tls1" ] || [ "$v" = "tls1_1" ]; then
			printf '' | timeout 8 openssl s_client -connect "$INSEC:5222" -starttls xmpp \
				-name lab.local -servername lab.local -"$v" -cipher 'DEFAULT@SECLEVEL=0' 2>&1 \
				| grep -E 'Protocol|Cipher|Verification|alert|error|New,' | head -5
		else
			printf '' | timeout 8 openssl s_client -connect "$INSEC:5222" -starttls xmpp \
				-name lab.local -servername lab.local -"$v" 2>&1 \
				| grep -E 'Protocol|Cipher|Verification|alert|error|New,' | head -5
		fi
	} >>"$EVID/04_tls_versions.txt" 2>&1 || true
	{
		echo "===== SEGURO $v ====="
		if [ "$v" = "tls1" ] || [ "$v" = "tls1_1" ]; then
			printf '' | timeout 8 openssl s_client -connect "$SEC:5222" -starttls xmpp \
				-name lab.local -servername lab.local -"$v" -cipher 'DEFAULT@SECLEVEL=0' \
				-CAfile /certs/ca.crt 2>&1 \
				| grep -E 'Protocol|Cipher|Verification|alert|error|New,' | head -5
		else
			printf '' | timeout 8 openssl s_client -connect "$SEC:5222" -starttls xmpp \
				-name lab.local -servername lab.local -"$v" -CAfile /certs/ca.crt 2>&1 \
				| grep -E 'Protocol|Cipher|Verification|alert|error|New,' | head -5
		fi
	} >>"$EVID/04_tls_versions.txt" 2>&1 || true
done
sed 's/^/  /' "$EVID/04_tls_versions.txt"

paso "5/7 · Intermediario controlado con certificado de atacante"
pkill -f 's_server -accept 8443' 2>/dev/null || true
openssl s_server -accept 8443 -cert /certs/attacker.crt -key /certs/attacker.key -www \
	>/dev/null 2>&1 &
SPID=$!
sleep 1
set +e
printf 'GET / HTTP/1.0\r\n\r\n' | timeout 6 openssl s_client -connect "$ANALISTA:8443" \
	-servername lab.local >"$EVID/05_mitm_sin_validacion.txt" 2>&1
RC1=$?
printf 'GET / HTTP/1.0\r\n\r\n' | timeout 6 openssl s_client -connect "$ANALISTA:8443" \
	-servername lab.local -CAfile /certs/ca.crt -verify_return_error \
	>"$EVID/05_mitm_con_validacion.txt" 2>&1
RC2=$?
set -e
echo "exit_code_sin_validacion=$RC1" >>"$EVID/05_mitm_sin_validacion.txt"
echo "exit_code_con_validacion=$RC2" >>"$EVID/05_mitm_con_validacion.txt"
kill "$SPID" 2>/dev/null || true
wait "$SPID" 2>/dev/null || true
SPID=""
nota "Sin validación: exit=$RC1 · Con validación: exit=$RC2 (distinto de 0 = rechazado)"

paso "6/7 · Mensaje SIN STARTTLS (autenticación y cuerpo en claro)"
iniciar_captura "$EVID/06_plaintext.pcap" "host $INSEC and tcp port 5222"
python3 /scripts/xmpp_session.py --role sender --jid alice@lab.local --password alice123 \
	--recipient bob@lab.local --message "HOLA-BOB-SIN-TLS-2026" --server "$INSEC" \
	--port 5222 --no-starttls --sasl PLAIN >"$EVID/06_emisor_claro.txt" 2>&1 || true
sleep 1
detener_captura

paso "7/7 · Análisis de las capturas"
python3 /scripts/analyze_cu10.py "$EVID/06_plaintext.pcap" "$EVID/03_message.pcap" \
	>"$EVID/07_analisis.txt" 2>&1 || true
sed 's/^/  /' "$EVID/07_analisis.txt"

resumen_evidencia "Caso 10"
printf '\nLectura para la exposición:\n'
printf '  · El servidor débil acepta versiones TLS antiguas y un certificado vencido.\n'
printf '  · El servidor endurecido exige TLS moderno y valida la CA del laboratorio.\n'
printf '  · Sin STARTTLS, el usuario y el mensaje viajan en claro y se leen en la captura.\n'
printf '  · Con validación de certificado, el intermediario es rechazado.\n'
printf '  · Mitigación: TLS 1.2+, certificados válidos, HSTS y validación estricta.\n'
