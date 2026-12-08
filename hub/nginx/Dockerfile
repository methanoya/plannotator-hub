FROM nginx:1.29-alpine
RUN apk add --no-cache openssl
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY index.html shim.js /usr/share/nginx/hub/
COPY --chmod=755 05-hub-init.sh /docker-entrypoint.d/
