# Tunnel endpoint. Two accounts:
#   tunnel   - key login; may only create remote Unix-socket forwards /run/hub/<sandbox>.sock
#   register - password login (HUB_REGISTER_PASSWORD); may only add one public key
FROM alpine:3.22
RUN apk add --no-cache openssh-server \
 && adduser -D -s /bin/sh tunnel && adduser -D -s /bin/sh register \
 && sed -i 's/^tunnel:!/tunnel:*/' /etc/shadow
COPY sshd_config /etc/ssh/sshd_config
COPY --chmod=755 start.sh register-key /usr/local/bin/
EXPOSE 22
CMD ["/usr/local/bin/start.sh"]
