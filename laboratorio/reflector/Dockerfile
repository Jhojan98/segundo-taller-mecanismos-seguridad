FROM python:3.12-alpine

# tcpdump permite conservar una captura continua del reflector; dnslib
# construye respuestas DNS válidas sin depender de un servidor BIND.
RUN apk add --no-cache tcpdump tzdata \
    && pip install --no-cache-dir dnslib==0.9.25

COPY reflector.py /opt/reflector.py
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 53/udp 123/udp 1900/udp
CMD ["/entrypoint.sh"]
