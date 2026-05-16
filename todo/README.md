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
