# Nova Link v1

Nova Link is an independent VPN transport. It needs a TURN service that permits the intended use and is reachable from the phone over TLS/TCP. The relay must be able to allocate IPv4 UDP sockets and send to the gateway. A working browser or conferencing app alone does not establish this. There is no direct fallback or conference dependency.

The phone connects to the configured TURN host with normal certificate and hostname validation. QUIC runs inside the resulting allocation with TLS 1.3, a private server certificate provisioned with the profile and ALPN `nova-link/1`. The first client stream authenticates with a random 32-byte secret over the encrypted channel. A zero byte confirms successful authentication. Each subsequent bidirectional stream begins with a TCP (1) or UDP (2) byte, a two-byte big-endian address length and a host:port string. Zero acknowledges successful connection, one rejects. TCP is a byte stream. Each UDP message has a two-byte big-endian length. UDP is ordered and reliable within each flow, which can increase latency under loss. The gateway rejects private, link-local and reserved addresses and connects to the validated IP. No destinations or credentials are logged by the gateway.

## Private deployment

Use a dedicated unprivileged account and an isolated egress network without privileged access to internal services. Limit inbound UDP to authorized relay addresses where possible. Keep identity files, pairing links and TURN credentials outside the repository. The server defaults to loopback. Provision locally on the gateway in a private directory. Replace the documentation address with the actual assigned IP.

```sh
cd packages/engine
go build -trimpath -o /usr/local/bin/novalink ./cmd/novalink
```

As the service account in a private directory outside the checkout, run the following commands.

```sh
umask 077
novalink -init
novalink -gateway 192.0.2.1:18443 -profile enrollment.txt
novalink -listen 192.0.2.1:18443
```

The service reads identity.json on startup. The enrollment link carries the public certificate and a secret shared by devices enrolled to this identity. Never distribute identity.json. To revoke access or renew before the one-year certificate expiry, generate a fresh identity in another private directory, restart with the new identity and re-enroll devices. No online credential service is involved.

In Nova VPN open Подписки → + → Nova Link. Enter the TURN hostname and port to test TCP/TLS and STUN without a password. Enter the gateway enrollment link and TURN login to test allocation, QUIC and gateway authentication. Then save, connect and use Проверка → Проверить по этапам. A verified HTTPS 204 confirms delivery through the active profile to the test site. Retest on the intended SIM without Wi-Fi.

After the QUIC session closes, a new flow requests a new allocation and session. Existing TCP streams do not migrate. A failed rejoin has a four-second cooldown. No automatic credential renewal. Short-lived TURN credentials must be replaced when they expire.

## Tests

`go test -race ./internal/novalink` runs an isolated TURN/TLS server, QUIC gateway and TCP and UDP endpoints on loopback. To additionally verify a real external HTTPS response, run `NOVA_TEST_HTTPS=1 go test -count=1 -v ./internal/novalink`. The optional request goes to cp.cloudflare.com through the local test relay and gateway.
