#!/bin/bash
# End-to-end test in a local Docker: hub install, registration, the sandbox hook and tunnel, routing.
# Uses its own Compose project, container names and ports; removes everything when done.
#   test/smoke.sh            (needs docker compose, openssl, ssh, python3, curl)
set -uo pipefail
ulimit -u 500                        # a hook regression must not fork-bomb the machine
cd "$(dirname "$0")/.."
ROOT=$PWD
W=$(mktemp -d "$ROOT/test/runtime.XXXXXX")
cp -r hub proxy "$W/"
export COMPOSE_PROJECT_NAME=hub-smoke COMPOSE_FILE="$W/hub/compose.yml:$ROOT/test/compose.override.yml"
HTTPS=49432 SSHP=42222 UP=28555 NAME=smoke-sbx
printf 'HUB_HTTPS_PORT=%s\nHUB_SSH_PORT=%s\nHUB_CERT_NAMES=hub-smoke.local\n' $HTTPS $SSHP > "$W/hub/.env"
C=$W/client; mkdir -p "$C/home"; echo '# a line from someone else' > "$C/persist.sh"
CENV=(env -u BASH_ENV HOME="$C/home" HUB_SSH_HOST=127.0.0.1 HUB_SSH_PORT=$SSHP HUB_NAME=$NAME
      HUB_PERSISTENT_FILE="$C/persist.sh" PLANNOTATOR_PORT=$UP)
H=$C/home/.plannotator-hub
fails=0 up_pid=
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; fails=$((fails+1)); }
check() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
shell() { timeout 20 env HOME="$C/home" BASH_ENV="$C/persist.sh" bash -c "${1:-true}"; }
loops() { local n=0 p; for p in $(pgrep -f -- '--loop'); do tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q "$H/tunnel.sh" && n=$((n+1)); done; echo $n; }
code() { curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' "$@"; }
cleanup() {
  [ -x "$H/tunnel.sh" ] && "$H/tunnel.sh" stop >/dev/null 2>&1
  [ -n "${C2:-}" ] && [ -x "$C2/home/.plannotator-hub/tunnel.sh" ] && "$C2/home/.plannotator-hub/tunnel.sh" stop >/dev/null 2>&1
  [ -x "$W/wk/.plannotator-hub/tunnel.sh" ] && "$W/wk/.plannotator-hub/tunnel.sh" stop >/dev/null 2>&1
  [ -n "$up_pid" ] && kill "$up_pid" 2>/dev/null
  (cd "$W/hub" && docker compose down --volumes --remove-orphans) >/dev/null 2>&1
  rm -rf "$W"
}
trap cleanup EXIT

# fake Plannotator: a page with <head> and root-absolute links, and an API
cat > "$W/up.py" <<'EOF'
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/api/'): b, t = b'{"ok":true}', 'application/json'
        else: b, t = b'<html><head><script src="/assets/app.js"></script></head><body>plan</body></html>', 'text/html'
        self.send_response(200); self.send_header('Content-Type', t); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
EOF
setsid python3 "$W/up.py" $UP </dev/null >/dev/null 2>&1 & up_pid=$!

echo "== hub"
(cd "$W/hub" && ./install.sh) > "$W/install1.log" 2>&1 && ok "hub install" || { bad "hub install"; tail -20 "$W/install1.log"; exit 1; }
RP=$(sed -n 's/^HUB_REGISTER_PASSWORD=//p' "$W/hub/.env"); AUTH=$(sed -n 's/^HUB_USER=//p' "$W/hub/.env"):$(sed -n 's/^HUB_PASSWORD=//p' "$W/hub/.env")
sum1=$(sha256sum "$W/hub/.env" "$W/hub/certs/cert.pem")
(cd "$W/hub" && ./install.sh) > "$W/install2.log" 2>&1
check "rerun keeps .env and certificate" test "$sum1" = "$(sha256sum "$W/hub/.env" "$W/hub/certs/cert.pem")"
sleep 2
B=https://127.0.0.1:$HTTPS
check "dashboard needs login"            test "$(code $B/)" = 401
check "public: install.sh without login" test "$(code $B/_hub/proxy/install.sh)" = 200
check "dashboard has the connect box"  sh -c "curl -sk --noproxy '*' -u '$AUTH' $B/ | grep -q 'Connect a sandbox'"
check "dashboard with login"             test "$(code -u "$AUTH" $B/)" = 200
export HUB_SSH_KEY; HUB_SSH_KEY=$(curl -sk --noproxy '*' -u "$AUTH" $B/_hub/ssh-host-key)
check "dashboard SSH key = sshd host key" test "$HUB_SSH_KEY" = "$(docker compose exec -T sshd cut -d' ' -f1,2 /etc/ssh/keys/ssh_host_ed25519_key.pub)"
check "hub install prints the SSH key"   grep -qF "Hub SSH key: $HUB_SSH_KEY" "$W/install1.log"
check "SSH key needs login"              test "$(code $B/_hub/ssh-host-key)" = 401

echo "== registration"
cat > "$W/reg" <<EOF
#!/bin/sh
# usage: PW=<password> reg <name> < key.pub
SSH_ASKPASS="$W/ask" SSH_ASKPASS_REQUIRE=force exec timeout 20 ssh -p $SSHP -o StrictHostKeyChecking=no \\
  -o UserKnownHostsFile=/dev/null -o PubkeyAuthentication=no register@127.0.0.1 "\$1" 2>&1
EOF
printf '#!/bin/sh\necho "$PW"\n' > "$W/ask"; chmod 700 "$W/ask" "$W/reg"
ssh-keygen -q -t ed25519 -N '' -f "$W/k2" -C x
out=$(PW=wrong "$W/reg" $NAME < "$W/k2.pub");                    check "wrong password refused" bash -c '! grep -q registered' <<<"$out"
out=$(PW=$RP "$W/reg" "$(printf 'ok\nx')" < "$W/k2.pub");       check "multi-line name refused" grep -q 'one line' <<<"$out"
out=$(PW=$RP "$W/reg" api < "$W/k2.pub");                         check "reserved name refused" grep -q reserved <<<"$out"
out=$(echo 'ssh-ed25519 AAAAnotakey x' | PW=$RP "$W/reg" $NAME);  check "bad key refused" grep -q 'not a valid' <<<"$out"

echo "== sandbox"
check "install needs HUB_SSH_HOST" sh -c "env -u HUB_SSH_HOST HOME='$C/home' HUB_NAME=$NAME HUB_PERSISTENT_FILE='$W/none' ./proxy/install.sh 2>&1 | grep -q 'set HUB_SSH_HOST'"
ssh-keygen -q -t ed25519 -N '' -f "$W/fakehost"
HUB_REGISTER_PASSWORD=$RP env -u BASH_ENV HOME="$W/wk" HUB_SSH_HOST=127.0.0.1 HUB_SSH_PORT=$SSHP HUB_NAME=smoke-wk \
  HUB_PERSISTENT_FILE="$W/wk.persist" PLANNOTATOR_PORT=$UP HUB_SSH_KEY="$(cut -d' ' -f1,2 "$W/fakehost.pub")" \
  ./proxy/install.sh > "$W/proxy-wk.log" 2>&1 && bad "wrong SSH key refused" \
  || check "wrong SSH key refused" grep -q 'Host key verification failed' "$W/proxy-wk.log"
"$W/wk/.plannotator-hub/tunnel.sh" stop >/dev/null 2>&1
check "install needs HUB_SSH_KEY" sh -c "env -u HUB_SSH_KEY HOME='$C/home' HUB_SSH_HOST=127.0.0.1 HUB_NAME=$NAME HUB_PERSISTENT_FILE='$W/none' ./proxy/install.sh 2>&1 | grep -q 'set HUB_SSH_KEY'"
HUB_REGISTER_PASSWORD=$RP "${CENV[@]}" ./proxy/install.sh > "$W/proxy1.log" 2>&1 && ok "proxy install" || { bad "proxy install"; tail -20 "$W/proxy1.log"; }
HUB_REGISTER_PASSWORD=$RP "${CENV[@]}" ./proxy/install.sh > "$W/proxy2.log" 2>&1
check "dedicated hub key created and used" grep -qxF "HUB_KEY=$C/home/.ssh/plannotator-hub" "$H/env"
check "rerun: key already registered" grep -q 'already registered' "$W/proxy2.log"
check "one marked block, other lines kept" test "$(grep -c 'plannotator-hub >>>' "$C/persist.sh")$(grep -c 'someone else' "$C/persist.sh")" = 11
check "password not stored" sh -c "! grep -rqF '$RP' '$C'"
sleep 3
check "status says connected"          sh -c "'$H/tunnel.sh' status | grep -q 'running, connected'"
check "status: review open on the port"  sh -c "'$H/tunnel.sh' status | grep -q 'a review is open on port $UP'"
check "port not stored in the env file"   sh -c "! grep -q PLANNOTATOR_PORT '$H/env'"
sed -i "s/^export PLANNOTATOR_PORT=$UP\$/export PLANNOTATOR_PORT=$((UP+1))/" "$C/persist.sh"
check "status follows the persistent file" sh -c "'$H/tunnel.sh' status | grep -q 'no review open on port $((UP+1))'"
sed -i "s/^export PLANNOTATOR_PORT=$((UP+1))\$/export PLANNOTATOR_PORT=$UP/" "$C/persist.sh"
# port drift: a process named plannotator without PLANNOTATOR_PORT is reported, one with it is not
mkdir -p "$W/bin" && cp "$(command -v sleep)" "$W/bin/plannotator"
env -u PLANNOTATOR_PORT "$W/bin/plannotator" 60 & drift_pid=$!
env PLANNOTATOR_PORT=$UP "$W/bin/plannotator" 60 & fine_pid=$!
sleep 0.5; st=$("$H/tunnel.sh" status)
check "status warns about a drifted process"  grep -q "plannotator (pid $drift_pid)" <<<"$st"
check "status leaves a correct process alone" sh -c "! grep -q 'pid $fine_pid' <<'EOF'
$st
EOF"
kill $drift_pid $fine_pid 2>/dev/null; wait $drift_pid $fine_pid 2>/dev/null
check "page through the tunnel"        test "$(code -u "$AUTH" $B/$NAME/)" = 200
check "page is rewritten for the prefix" sh -c "curl -sk --noproxy '*' -u '$AUTH' $B/$NAME/ | grep -q 'src=\"/$NAME/assets/app.js\"'"
check "/name redirects to /name/"      test "$(code -u "$AUTH" $B/$NAME)" = 302
check "redirect keeps the query"        sh -c "curl -sk --noproxy '*' -u '$AUTH' -o /dev/null -w '%{redirect_url}' '$B/$NAME?x=1' | grep -q '/$NAME/?x=1'"
check "root-absolute API by Referer"   test "$(code -u "$AUTH" -H "Referer: https://127.0.0.1:$HTTPS/$NAME/" $B/api/plan)" = 200

echo "== bootstrap from the hub (second sandbox, no clone)"
check "public: PLANNOTATOR.md without login"  test "$(code $B/_hub/proxy/PLANNOTATOR.md)" = 200
check "dashboard data needs login"            test "$(code $B/_hub/setup.json)" = 401
PIN=$(curl -sk --noproxy '*' -u "$AUTH" $B/_hub/setup.json | python3 -c 'import json,sys; print(json.load(sys.stdin)["pin"])')
CPIN=sha256//$(openssl x509 -in "$W/hub/certs/cert.pem" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | openssl base64 -A)
check "dashboard pin = certificate key pin"   test "$PIN" = "$CPIN"
check "wrong pin refused" sh -c "! curl -fsS -k --noproxy '*' --pinnedpubkey 'sha256//AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' $B/_hub/proxy/install.sh"
C2=$W/client2; mkdir -p "$C2/home/dl"; : > "$C2/persist.sh"
(cd "$C2/home/dl" && curl -fsS -k --noproxy '*' --pinnedpubkey "$PIN" --fail-early --remote-name-all \
   "$B/_hub/proxy/install.sh" "$B/_hub/proxy/register.sh" "$B/_hub/proxy/tunnel.sh" && chmod +x *.sh) \
  && ok "download with the pin" || bad "download with the pin"
(cd "$C2/home/dl" && HUB_REGISTER_PASSWORD=$RP env -u BASH_ENV HOME="$C2/home" HUB_SSH_HOST=127.0.0.1 HUB_SSH_PORT=$SSHP \
  HUB_NAME=smoke-two HUB_PERSISTENT_FILE="$C2/persist.sh" PLANNOTATOR_PORT=$UP ./install.sh) > "$W/proxy-two.log" 2>&1 \
  && ok "install from the downloaded files" || { bad "install from the downloaded files"; tail -5 "$W/proxy-two.log"; }
sleep 3
check "second sandbox page"                   test "$(code -u "$AUTH" $B/smoke-two/)" = 200
"$C2/home/.plannotator-hub/tunnel.sh" stop >/dev/null 2>&1

echo "== hook"
"$H/tunnel.sh" stop >/dev/null
pids=(); for i in $(seq 20); do shell & pids+=($!); done; wait "${pids[@]}"; sleep 2
check "20 concurrent shells -> 1 tunnel" test "$(loops)" = 1
check "hook prints nothing"             test "$(shell 'echo hi' 2>&1)" = hi
pg=$(cat "$H/tunnel.pid"); kill -9 -- -"$pg"; sleep 1; shell; sleep 4
check "after kill -9, next shell restarts it" test "$(loops)" = 1
check "page after restart"              test "$(code -u "$AUTH" $B/$NAME/)" = 200
old=$(cat "$H/tunnel.pid")
HUB_REGISTER_PASSWORD=$RP "${CENV[@]}" ./proxy/install.sh > "$W/proxy3.log" 2>&1
check "reinstall restarts the tunnel"   test "$(cat "$H/tunnel.pid")" != "$old" -a "$(loops)" = 1
HUB_REGISTER_PASSWORD=wrong "${CENV[@]}" ./proxy/install.sh > "$W/proxy4.log" 2>&1
sleep 4
check "wrong-password rerun fails but keeps the tunnel" sh -c "grep -q 'registration failed' '$W/proxy4.log' && [ \"\$(curl -sk --noproxy '*' -o /dev/null -w '%{http_code}' -u '$AUTH' $B/$NAME/)\" = 200 ]"
ssh-keygen -q -t ed25519 -N '' -f "$W/k3" -C k3
(cd "$W" && HUB_REGISTER_PASSWORD=$RP "${CENV[@]}" "$ROOT/proxy/install.sh" k3.pub) > "$W/proxy6.log" 2>&1
check "relative key path is stored absolute" grep -qxF "HUB_KEY=$W/k3" "$H/env"
sleep 4
check "tunnel works with that key"      test "$(code -u "$AUTH" $B/$NAME/)" = 200

echo "== certificate"
sed -i 's/^HUB_CERT_NAMES=.*/HUB_CERT_NAMES=rotated.local/' "$W/hub/.env"
(cd "$W/hub" && ./install.sh) > "$W/install3.log" 2>&1; sleep 3
check "new names -> nginx serves the new certificate" sh -c "echo | openssl s_client -connect 127.0.0.1:$HTTPS 2>/dev/null | openssl x509 -noout -ext subjectAltName | grep -q rotated.local"
sleep 8
check "tunnel back after the hub restart" test "$(code -u "$AUTH" $B/$NAME/)" = 200

echo; [ $fails = 0 ] && echo "smoke: all passed" || echo "smoke: $fails failed"
exit $fails
