# Simple Drive

A Rails API (API mode, SQLite) that stores and retrieves blobs through one storage interface, with interchangeable backends: the local filesystem, the database itself, S3-compatible object storage (tested against SeaweedFS), and an FTP server (tested against pyftpdlib). The S3 backend uses `Net::HTTP` and a hand-written AWS Signature V4 signer — no S3 SDK or gem. The FTP backend uses Ruby's `Net::FTP` in binary, passive mode.

## Requirements

- Ruby 3.3.14 (see `.ruby-version`) and Bundler, with `ruby` and `bundle` on your `PATH`
- Rails 8.1.4.1, SQLite (via the `sqlite3` gem)
- Optional, for the S3 backend: SeaweedFS (the `weed` binary from its GitHub releases)
- Optional, for the FTP backend: Python with `pyftpdlib` (`pip install pyftpdlib`)

## Setup

The `sh` blocks in this README assume a POSIX shell (macOS/Linux, Git Bash or WSL) with Ruby and Bundler on `PATH`.

```sh
bundle install
cp .env.example .env        # then set API_TOKEN (and any backend settings)
bin/rails db:prepare        # creates storage/development.sqlite3 from db/schema.rb
bin/rails server            # http://localhost:3000
```

On Windows PowerShell, use `Copy-Item` and `ruby bin/rails`:

```powershell
bundle install
Copy-Item .env.example .env   # then edit .env and set API_TOKEN (and any backend settings)
ruby bin/rails db:prepare
ruby bin/rails server
```

`bin/setup` runs `bundle install` and `db:prepare` and then starts the server, but it does not create `.env`; copy `.env.example` to `.env` first. On Windows it fails with `Exec format error` when it calls `bin/rails`, so use the explicit commands above.

The app refuses to start when:

- `STORAGE_BACKEND` is set to anything other than `local`, `database`, `s3` or `ftp`;
- `API_TOKEN` is missing or blank;
- `STORAGE_BACKEND` is `local` (or unset) and `LOCAL_STORAGE_PATH` is missing or blank;
- `STORAGE_BACKEND` is `s3` and any of `S3_ENDPOINT`, `S3_BUCKET`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` is missing or blank;
- `STORAGE_BACKEND` is `ftp` and any of `FTP_HOST`, `FTP_PORT`, `FTP_USER`, `FTP_PASSWORD` is missing or blank, or `FTP_PORT` is not numeric.

`GET /up` is the Rails health check and the only route that does not require the token.

## Environment variables

| Variable | Required when | Meaning |
|---|---|---|
| `API_TOKEN` | always | Bearer token every request must send (`Authorization: Bearer <token>`) |
| `STORAGE_BACKEND` | optional, default `local` | which backend new uploads go to: `local`, `database`, `s3`, `ftp` |
| `LOCAL_STORAGE_PATH` | `STORAGE_BACKEND=local` (or unset) | directory for the local backend, relative to the Rails root (e.g. `./storage/blobs`) |
| `S3_ENDPOINT` | `STORAGE_BACKEND=s3` | base URL of the S3-compatible service, e.g. `http://localhost:8333` |
| `S3_BUCKET` | `STORAGE_BACKEND=s3` | bucket name, e.g. `simple-drive` |
| `S3_REGION` | `STORAGE_BACKEND=s3` | signing region, e.g. `us-east-1` |
| `S3_ACCESS_KEY_ID` | `STORAGE_BACKEND=s3` | access key id |
| `S3_SECRET_ACCESS_KEY` | `STORAGE_BACKEND=s3` | secret access key |
| `FTP_HOST`, `FTP_PORT`, `FTP_USER`, `FTP_PASSWORD` | `STORAGE_BACKEND=ftp` | FTP server host, port, username and password |

`.env` is loaded in development and test only (`dotenv-rails`); in production set real environment variables.

## Running each backend

Start the server the same way for every backend (`bin/rails server`); only the variables in `.env` change.

### local (default)

```sh
STORAGE_BACKEND=local
LOCAL_STORAGE_PATH=./storage/blobs
```

Each blob is written to `$LOCAL_STORAGE_PATH/<storage_key>` — one file per upload, named by the server-generated UUID.

### database

```sh
STORAGE_BACKEND=database
```

The bytes are stored in the `blob_contents` table (`storage_key`, `data` binary) in the same SQLite database as the metadata.

### s3

```sh
STORAGE_BACKEND=s3
S3_ENDPOINT=http://localhost:8333
S3_BUCKET=simple-drive
S3_REGION=us-east-1
S3_ACCESS_KEY_ID=admin
S3_SECRET_ACCESS_KEY=secret
```

Start SeaweedFS locally with the access keys set (without them it accepts unsigned requests, so the signing is never checked):

```sh
AWS_ACCESS_KEY_ID=admin AWS_SECRET_ACCESS_KEY=secret S3_BUCKET=simple-drive ./weed mini -dir=./tmp/seaweed
```

In PowerShell:

```powershell
$env:AWS_ACCESS_KEY_ID="admin"; $env:AWS_SECRET_ACCESS_KEY="secret"; $env:S3_BUCKET="simple-drive"
.\weed.exe mini -dir=./tmp/seaweed
```

Create the bucket once (path-style request, signed by curl):

```sh
curl --aws-sigv4 "aws:amz:us-east-1:s3" --user admin:secret -X PUT http://127.0.0.1:8333/simple-drive
```

Objects are stored at `{S3_ENDPOINT}/{S3_BUCKET}/{storage_key}` using path-style URLs.

### ftp

```sh
STORAGE_BACKEND=ftp
FTP_HOST=127.0.0.1
FTP_PORT=2121
FTP_USER=user
FTP_PASSWORD=pass
```

Start pyftpdlib locally (writable, so the adapter can store files):

```sh
pip install pyftpdlib
python -m pyftpdlib -w -p 2121 -u user -P pass -d ./tmp/ftp_root
```

In PowerShell:

```powershell
py -m pyftpdlib -w -p 2121 -u user -P pass -d ./tmp/ftp_root
```

Blobs are uploaded with `STOR <storage_key>` and downloaded with `RETR <storage_key>` in binary, passive mode (`TYPE I`, `PASV`); the files land in the pyftpdlib root folder (`-d`). On Windows, use `127.0.0.1` rather than `localhost` to avoid the IPv6-first connection delay.

### Switching backends

Uploads go to the backend named in `STORAGE_BACKEND`; downloads use the `backend` column saved in the blob's row. Changing `STORAGE_BACKEND` therefore does not break existing blobs: a blob uploaded to `local` still downloads after switching to `database` (as long as the original backend's storage is still there). If the original backend's settings are missing or invalid, the download returns `502 {"error":"storage backend failed"}` and the misconfigured variable is logged (its name only, never its value).

## API and curl examples

Every request needs `Authorization: Bearer <API_TOKEN>`. Missing or wrong token: `401 {"error":"Unauthorized"}`.

```sh
TOKEN=change-me-to-a-secret-token   # must match API_TOKEN in .env
BASE=http://localhost:3000
```

### Upload a blob — `POST /v1/blobs`

```sh
curl -i -X POST "$BASE/v1/blobs" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"id": "hello.txt", "data": "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh"}'
```

```json
HTTP/1.1 201 Created
{"id":"hello.txt","size":"27","created_at":"2026-12-22T15:30:00Z"}
```

`data` is strict Base64; the stored size is the number of decoded bytes. Empty `data` is valid (`"size":"0"`).

### Download a blob — `GET /v1/blobs/<id>`

```sh
curl -i "$BASE/v1/blobs/hello.txt" -H "Authorization: Bearer $TOKEN"
```

```json
HTTP/1.1 200 OK
{"id":"hello.txt","data":"SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh","size":"27","created_at":"2026-12-22T15:30:00Z"}
```

### ids with slashes, dots and spaces

`id` is any string. Percent-encode it in the URL:

```sh
curl -X POST "$BASE/v1/blobs" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"id": "docs/2026/report v1.2.pdf", "data": "aGk="}'

curl "$BASE/v1/blobs/docs%2F2026%2Freport%20v1.2.pdf" -H "Authorization: Bearer $TOKEN"
```

Both `%2F` and a literal `/` in the path reach the same blob (the route is `get "/v1/blobs/*id", format: false`).

### Error examples

```sh
# 400 — data is not strict Base64
curl -i -X POST "$BASE/v1/blobs" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"id": "bad", "data": "not base64!"}'
# {"error":"data must be strict base64"}

# 400 — missing field
curl -i -X POST "$BASE/v1/blobs" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"id": "bad"}'
# {"error":"data is required"}

# 409 — id already exists (never overwritten)
curl -i -X POST "$BASE/v1/blobs" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"id": "hello.txt", "data": "aGk="}'
# {"error":"a blob with this id already exists"}

# 404 — unknown id
curl -i "$BASE/v1/blobs/no-such-id" -H "Authorization: Bearer $TOKEN"
# {"error":"blob not found"}

# 401 — missing token
curl -i "$BASE/v1/blobs/hello.txt"
# {"error":"Unauthorized"}
```

### Status codes

| Case | Status | Body |
|---|---|---|
| Upload OK | 201 | `{"id", "size", "created_at"}` |
| Invalid JSON, missing field, non-string field, empty `id` | 400 | `{"error": "..."}` |
| `data` is not strict Base64 | 400 | `{"error": "data must be strict base64"}` |
| `id` already exists (never overwritten) | 409 | `{"error": "a blob with this id already exists"}` |
| Storage backend fails on upload (no metadata row is saved) | 502 | `{"error": "storage backend failed"}` |
| Download OK | 200 | `{"id", "data", "size", "created_at"}` |
| Unknown id | 404 | `{"error": "blob not found"}` |
| Backend failure or missing content on download | 502 | `{"error": "storage backend failed"}` |
| Missing or wrong token | 401 | `{"error": "Unauthorized"}` |
| Unknown path or wrong method under `/v1` | 404 | `{"error": "not found"}` |

`size` is returned as a string in JSON (`"27"`) and stored as an integer in the database. `created_at` is UTC in ISO 8601 with `Z`.

## Design decisions

- **Thin controller, service objects.** `BlobsController` only turns HTTP into JSON and back. `Blobs::Create` validates, checks for a duplicate, stores the bytes and inserts the row; `Blobs::Fetch` looks up the row and reads the bytes from the row's backend. Each failure is a small typed exception mapped to a status code in the controller.
- **One storage interface, one factory.** Every adapter implements `put(key, bytes)` and `get(key)` and raises `Storage::Error` on failure. `Storage::Factory.build(name)` is the only place that names concrete adapter classes; controllers never mention them. That is what makes the backends interchangeable and why a failing backend becomes a 502 without adapter-specific code in the controller.
- **Downloads use the blob's own backend.** The `backend` column is saved with each row, so `STORAGE_BACKEND` only decides where new uploads go. Backend settings are read through `Storage::Config`, which raises `Storage::Error` for a missing or invalid value (logging the variable name, never its value), so even a download of an old blob whose backend is no longer configured returns a JSON 502 rather than a 500.
- **Server-generated storage keys.** `storage_key` is a random UUID created per upload and never derived from the client's `id`. The local and FTP adapters also refuse any key that is not a UUID, so client input can never become part of a filesystem path or an FTP command. The client's `id` lives only in `blobs.blob_id`.
- **Upload order: validate → duplicate check → `put` → insert the row.** A backend failure happens before the metadata insert, so a failed upload leaves no row behind (502). The unique index on `blobs.blob_id` is the final guard: a concurrent duplicate raises `ActiveRecord::RecordNotUnique`, which is also returned as 409. An existing blob is never overwritten.
- **Strict Base64.** `Base64.strict_decode64` rejects whitespace, missing padding and non-alphabet characters. Empty `data` decodes to zero bytes and is accepted.
- **`size` as string in JSON, integer in the database.** The API returns `size` as a string (e.g. `"27"`), the column is an integer. `created_at` is stored in UTC and returned as ISO 8601 with `Z`.
- **Route for arbitrary ids.** `get "/v1/blobs/*id", format: false` lets an `id` contain `/`, `.`, spaces or any other text; `format: false` stops Rails from treating a trailing `.json`/`.txt` as a format extension. A JSON 404 catch-all under `/v1` means unknown paths and wrong methods return JSON instead of Rails' HTML error page.
- **Auth in one place.** `ApplicationController#authenticate!` runs before every action. The token is compared in constant time by hashing both sides with SHA-256 and using `ActiveSupport::SecurityUtils.secure_compare`. `/up` is the Rails health check and stays public.
- **Startup checks.** Initializers fail fast for an unknown `STORAGE_BACKEND`, a missing `API_TOKEN`, a missing `LOCAL_STORAGE_PATH` when the local backend is active, missing `S3_*` variables when the S3 backend is active, and missing `FTP_*` variables or a non-numeric `FTP_PORT` when the FTP backend is active.
- **S3 without an SDK.** `Storage::S3Adapter` uses `Net::HTTP` with open/read/write timeouts and path-style URLs (`{endpoint}/{bucket}/{key}`). Each request is signed by `S3::Signer`, a hand-written AWS Signature V4 implementation using only `OpenSSL::HMAC`, `Digest::SHA256` and `Time`: it hashes the payload, builds the canonical request and the string-to-sign, derives the signing key through the HMAC chain (date → region → service → `aws4_request`) and adds the `Authorization` header. Non-2xx responses, timeouts and connection errors all become `Storage::Error`.
- **FTP without an extra protocol library.** `Storage::FtpAdapter` uses Ruby's `Net::FTP` (the `net-ftp` gem, a bundled gem since Ruby 3.1) in binary (`TYPE I`), passive (`PASV`) mode with open/read timeouts. `put` sends `STOR <key>` with `storbinary` from a `StringIO`; `get` collects `retrbinary("RETR <key>")` chunks into an ASCII-8BIT buffer. Like the local adapter it accepts only server-generated UUID keys, keeping client input out of FTP commands. FTP reply errors, timeouts and socket errors become `Storage::Error`, and each operation ends with `QUIT` and closes its connection.
- **Invalid bodies always produce JSON.** A body with invalid bytes makes Rails' own parameter parsing raise `ActionController::BadRequest` before the action runs; `ApplicationController#process_action` turns that into a JSON 400 like every other bad request.
- **Known limitation: orphaned bytes on a concurrent duplicate upload.** If two requests upload the same new `id` at the same time, both may `put` before either inserts the row. The unique index on `blobs.blob_id` still lets only one insert win and returns 409 to the other (the original is never overwritten), but the losing request's bytes remain in the backend with no row referencing them. They are unreachable through the API; the spec's upload order and unique-index rule make this acceptable.
- **Tests.** Minitest covers the SigV4 signer, every adapter (the S3 adapter against a small in-process HTTP stub; the FTP adapter's key validation and error wrapping offline) and integration tests for auth and both endpoints across every row of the status table. Live tests for S3 (SeaweedFS) and FTP (pyftpdlib) run when their server is listening and are skipped with a clear message otherwise, so `bin/rails test` never needs an external service.

## Project layout

```
app/controllers/application_controller.rb   auth, JSON error handling
app/controllers/blobs_controller.rb         POST /v1/blobs, GET /v1/blobs/*id
app/services/blobs/create.rb                validation, duplicate check, put, row insert
app/services/blobs/fetch.rb                 row lookup, read from the row's backend
app/services/storage/                      Storage::Error, Factory, LocalAdapter, DatabaseAdapter, S3Adapter, FtpAdapter
app/services/s3/signer.rb                  hand-written AWS Signature V4
config/initializers/api_token.rb           boot check: API_TOKEN
config/initializers/storage.rb             boot checks: LOCAL_STORAGE_PATH, S3_*, FTP_* variables
db/schema.rb                               blobs, blob_contents
```
