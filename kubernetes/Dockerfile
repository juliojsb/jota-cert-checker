# syntax=docker/dockerfile:1.7
FROM alpine:3.22

# bash, coreutils: the script needs bash's /dev/tcp and GNU date/realpath/timeout
RUN apk add --no-cache bash openssl ca-certificates coreutils sed mutt ssmtp \
 && adduser -D -u 10001 -h /home/jota jota

# Script pinned to a commit and verified. To update: change both ARGs.
ARG SCRIPT_COMMIT=b52bcddced3758e784148a500300d9540743c6d7
ARG SCRIPT_SHA256=dd1ce2003ec697fd5bf322550a5d81dd20e51f3903cde3b7a7c4ebd0261a863f
ADD --chmod=755 --checksum=sha256:${SCRIPT_SHA256} \
    https://raw.githubusercontent.com/juliojsb/jota-cert-checker/${SCRIPT_COMMIT}/jota-cert-checker.sh \
    /home/jota/jota-cert-checker.sh
COPY --chmod=755 send-report.sh /home/jota/send-report.sh

# Only /tmp needs to be writable, so the container can run read-only
ENV HOME=/tmp \
    TMPDIR=/tmp \
    SITES_FILE=/config/sitelist \
    html_file=/tmp/certs_check.html \
    warning_days=30 \
    alert_days=14

WORKDIR /home/jota
USER 10001:10001
ENTRYPOINT ["/home/jota/send-report.sh"]
