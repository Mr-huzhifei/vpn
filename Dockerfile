# ========================================================
# Stage: Builder
# ========================================================
FROM golang:1.26-alpine AS builder
WORKDIR /app
ARG TARGETARCH
ARG TARGETVARIANT

RUN apk --no-cache --update add \
  build-base \
  gcc \
  curl \
  unzip \
  jq

COPY . .

ENV CGO_ENABLED=1
ENV CGO_CFLAGS="-D_LARGEFILE64_SOURCE"
RUN go build -ldflags "-w -s" -o build/huzf main.go
RUN sh ./DockerInit.sh "$TARGETARCH" "$TARGETVARIANT"

# ========================================================
# Stage: Final Image of huzf
# ========================================================
FROM alpine
ENV TZ=Asia/Tehran
WORKDIR /app
RUN mkdir -p /usr/local/huzf/bin
COPY --from=builder /usr/local/huzf/bin/xray /usr/local/huzf/bin/xray
COPY --from=builder /usr/local/huzf/bin/XRAY_VERSION /usr/local/huzf/bin/XRAY_VERSION
RUN chmod 755 /usr/local/huzf/bin/xray

RUN apk add --no-cache --update \
  ca-certificates \
  tzdata \
  fail2ban \
  bash \
  curl \
  openssl

COPY --from=builder /app/build/ /app/
COPY --from=builder /app/DockerEntrypoint.sh /app/
COPY --from=builder /app/huzf.sh /usr/bin/huzf


# Configure fail2ban
RUN rm -f /etc/fail2ban/jail.d/alpine-ssh.conf \
  && cp /etc/fail2ban/jail.conf /etc/fail2ban/jail.local \
  && sed -i "s/^\[ssh\]$/&\nenabled = false/" /etc/fail2ban/jail.local \
  && sed -i "s/^\[sshd\]$/&\nenabled = false/" /etc/fail2ban/jail.local \
  && sed -i "s/#allowipv6 = auto/allowipv6 = auto/g" /etc/fail2ban/fail2ban.conf

RUN chmod +x \
  /app/DockerEntrypoint.sh \
  /app/huzf \
  /usr/bin/huzf

ENV XRAY_BINARY_PATH="/usr/local/huzf/bin/xray"
ENV XRAY_LOCATION_ASSET="/app/bin"
EXPOSE 2053
VOLUME [ "/etc/huzf" ]
CMD [ "./huzf" ]
ENTRYPOINT [ "/app/DockerEntrypoint.sh" ]
