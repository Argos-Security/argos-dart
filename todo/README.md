# Argos Dart SDK — Todo Demo

A minimal Shelf-based todo app that demonstrates the **Argos Dart SDK**
middleware blocking XSS and SQL-injection payloads in real time.

## Run

```bash
# From this directory
dart pub get
ARGOS_API_KEY=your_argos_api_key dart run bin/server.dart
```

The server listens on `http://localhost:8080` by default. Override with `PORT`:

```bash
PORT=3000 dart run bin/server.dart
```

If no `ARGOS_API_KEY` env var is set, the demo falls back to a hardcoded key —
**replace it with yours before publishing**.

### Offline run (mock gateway)

The repo ships a mock gateway, so the demo works with no API key and no
network — this is how CI boots it:

```bash
# From the repository root
dart run tool/mock_argos_server.dart --port 18802 &
ARGOS_BASE_URL=http://127.0.0.1:18802 PORT=8080 dart run todo/bin/server.dart
```

`tool/ci_shelf_smoke.sh` does the same thing end to end (boot both, smoke the
three routes, assert a live BLOCK) and is what the `Integration · Shelf demo`
job runs.

The middleware waits for a blocklist check on every request, so the demo caps
that wait with `ARGOS_TIMEOUT_MS` (default `2000`) and `ARGOS_MAX_RETRIES`
(default `0`): an unreachable gateway fails open quickly instead of holding
requests for the SDK's 30 s × 3 retry budget.

## What to try

Open [http://localhost:8080](http://localhost:8080) and:

1. **Add a normal todo** like `Buy milk` → saved ✅
2. **Try to inject XSS**: `<script>alert('xss')</script>` → blocked 🚫
3. **Try SQL injection**: `'; DROP TABLE users; --` → blocked 🚫
4. **Refresh the page after a block** — your IP is now in the local cache + dashboard blocklist, so even safe requests are rejected
5. **Clear the blocklist** to recover:

   ```bash
   curl -X DELETE http://localhost:8080/api/argos/blocklist
   ```

## What the responses look like

**Allowed (XSS-free):**
```http
HTTP/1.1 200 OK
content-type: application/json

{"id":3,"text":"Buy milk","completed":false}
```

**Blocked (XSS detected):**
```http
HTTP/1.1 403 Forbidden
x-argos-verdict: BLOCK
x-argos-reason: Request blocked by Argos security policy
content-type: application/json

{"error":"blocked","reason":"Request blocked by Argos security policy"}
```

## Files

| Path | Purpose |
|---|---|
| `bin/server.dart` | Shelf server with Argos middleware in sync mode |
| `public/static/index.html` | Frontend with a text input — try entering XSS payloads |
| `pubspec.yaml` | Depends on `argos_sdk` via local path (`../`) |
