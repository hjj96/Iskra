"""HTTP API for the Iskra community Workshop."""

import argparse
import base64
from collections import OrderedDict, deque
from contextlib import closing, contextmanager
import hashlib
from html import escape
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import ip_address
import json
import logging
import os
from pathlib import Path
import re
import secrets
import sqlite3
import threading
import time
import unicodedata
from urllib.parse import parse_qs, urlsplit
from uuid import uuid4

from policy import DEFAULT_BLOCKLIST, PAGES, RULES_VERSION, SUPPORT_EMAIL, NameFilter, public_page


PAGE_SIZE = 24
MAX_BUILDS = 30
MAX_REPORTS_PER_DAY = 20
MAX_BLUEPRINT_BYTES = 24_000
MAX_BODY_BYTES = 26_000
LOGGER = logging.getLogger("iskra.gallery")
ID = re.compile(r"[a-f0-9]{32}")
TOKEN = re.compile(r"[A-Za-z0-9_-]{43}")
BLUEPRINT = re.compile(r"build=([A-Za-z0-9_-]+)")
PARTS = {"head", "core", "arms", "legs", "back"}
SLOTS = {"armL", "armR", "shL", "shR", "back", "chest"}
ROBOTS = {"iskra", "razryad", "goliath", "osa", "pepel", "omega"}
SHARE_SCRIPT = """
const code = document.getElementById('blueprint-code');
const status = document.getElementById('copy-status');
document.getElementById('copy-code').addEventListener('click', async () => {
    try {
        await navigator.clipboard.writeText(code.value);
        status.textContent = 'Код скопирован';
    } catch {
        code.select();
        status.textContent = 'Скопируйте выделенный код';
    }
});
"""
SHARE_SCRIPT_HASH = base64.b64encode(hashlib.sha256(SHARE_SCRIPT.encode("utf-8")).digest()).decode("ascii")
SCHEMA = """
CREATE TABLE IF NOT EXISTS profiles (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    token_hash BLOB NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS builds (
    id TEXT PRIMARY KEY,
    author TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    code TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    hidden INTEGER NOT NULL DEFAULT 0 CHECK (hidden IN (0, 1))
);
CREATE INDEX IF NOT EXISTS builds_author ON builds(author);
CREATE INDEX IF NOT EXISTS builds_new ON builds(hidden, created_at DESC, id DESC);
CREATE TABLE IF NOT EXISTS votes (
    build TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
    voter TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    PRIMARY KEY (build, voter)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS votes_voter ON votes(voter);
CREATE TABLE IF NOT EXISTS reports (
    build TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
    reporter TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (build, reporter)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS reports_reporter ON reports(reporter);
CREATE TABLE IF NOT EXISTS suspended_profiles (
    profile TEXT PRIMARY KEY REFERENCES profiles(id) ON DELETE CASCADE
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS blocked (
    viewer TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    author TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    PRIMARY KEY (viewer, author)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS blocked_author ON blocked(author);
"""


class APIError(Exception):
    def __init__(self, status, code, *, retry_after=None):
        super().__init__(code)
        self.status = status
        self.code = code
        self.retry_after = retry_after


def normalize_name(value, name_filter):
    if not isinstance(value, str):
        raise APIError(400, "invalid_name")
    normalized = unicodedata.normalize("NFC", value.strip())
    invalid_categories = {"Cc", "Cf", "Cs", "Zl", "Zp"}
    if not 1 <= len(normalized) <= 64 or any(
        unicodedata.category(character) in invalid_categories for character in normalized
    ):
        raise APIError(400, "invalid_name")
    if not name_filter.permits(normalized):
        raise APIError(422, "name_moderation")
    return normalized


def validate_code(value):
    if not isinstance(value, str) or len(value) > MAX_BLUEPRINT_BYTES:
        raise APIError(400, "invalid_blueprint")
    match = BLUEPRINT.fullmatch(value)
    if not match:
        raise APIError(400, "invalid_blueprint")
    token = match[1]
    padded = token + "=" * (-len(token) % 4)
    try:
        payload = json.loads(base64.b64decode(padded, altchars=b"-_", validate=True).decode("utf-8"))
    except (ValueError, RecursionError):
        raise APIError(400, "invalid_blueprint") from None
    if not isinstance(payload, dict) or not isinstance(payload.get("base"), str) or payload["base"] not in ROBOTS:
        raise APIError(400, "invalid_blueprint")
    for key, names in (("parts", PARTS), ("slots", SLOTS)):
        entries = payload.get(key)
        if not isinstance(entries, dict) or set(entries) - names:
            raise APIError(400, "invalid_blueprint")
        for entry in entries.values():
            if key == "slots" and entry is None:
                continue
            if not isinstance(entry, dict) or any(
                not isinstance(item, str | int | type(None)) for item in entry.values()
            ):
                raise APIError(400, "invalid_blueprint")
            if key == "slots" and (not isinstance(entry.get("id"), str) or not 1 <= len(entry["id"]) <= 64):
                raise APIError(400, "invalid_blueprint")
    return value


def digest_token(token):
    return hashlib.sha256(token.encode("ascii")).digest()


def share_page(build):
    name = escape(build["name"])
    author = escape(build["author"]["name"])
    code = escape(build["code"])
    build_id = escape(build["id"])
    return f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark">
<meta property="og:title" content="{name} · Искра">
<meta property="og:description" content="Сборка пилота {author}. Откройте чертёж в «Искре».">
<title>{name} · Искра</title>
<style>
:root{{font:17px system-ui,sans-serif;color:#fff;background:#10151a}}
body{{margin:0;padding:24px}}
main{{max-width:450px;margin:10vh auto 0}}
header{{color:#a4e6f5;font-weight:700;letter-spacing:.06em}}
h1{{font-size:2rem;margin:.6em 0 .35em;overflow-wrap:anywhere}}
small,label{{color:#c6d2de;display:block;overflow-wrap:anywhere}}
.button,button{{display:inline-block;box-sizing:border-box;padding:12px 16px;border-radius:8px;
border:1px solid #4f7487;color:#f5fdff;background:#1a3241;font:inherit;text-decoration:none;cursor:pointer}}
.button{{margin:24px 0}}
textarea{{display:block;width:100%;resize:vertical;box-sizing:border-box;margin:8px 0 12px;padding:10px;
background:#19202a;color:#f5fdff;border:1px solid #454f5b;border-radius:8px;overflow-wrap:anywhere}}
</style>
</head>
<body>
<main>
<header>ПРОТОКОЛ «ИСКРА»</header>
<h1>{name}</h1>
<small>Пилот {author}</small>
<a class="button" href="iskra://build/{build_id}">Открыть в игре</a>
<label for="blueprint-code">Код для импорта в мастерской</label>
<textarea id="blueprint-code" rows="3" readonly>{code}</textarea>
<button id="copy-code" type="button">Скопировать код</button>
<p id="copy-status" role="status"></p>
<small><a style="color:#a4e6f5" href="/support">Поддержка и жалобы</a></small>
</main>
<script>{SHARE_SCRIPT}</script>
</body>
</html>
"""


class Gallery:
    def __init__(self, database, *, support_email=None, blocklist=DEFAULT_BLOCKLIST, require_rules=False):
        self.database = database
        self.support_email = support_email
        self.name_filter = NameFilter(blocklist)
        self.require_rules = require_rules
        with self.connect() as db:
            db.execute("PRAGMA journal_mode = WAL")
            db.executescript(SCHEMA)

    @contextmanager
    def connect(self, *, write=False):
        with closing(sqlite3.connect(self.database, timeout=5)) as db, db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA foreign_keys = ON")
            if write:
                db.execute("BEGIN IMMEDIATE")
            yield db

    @staticmethod
    def profile(db, profile_id, *, allow_suspended=False):
        row = db.execute(
            """SELECT id, name FROM profiles WHERE id = ? AND
               (? OR NOT EXISTS (SELECT 1 FROM suspended_profiles WHERE profile = id))""",
            (profile_id, allow_suspended),
        ).fetchone()
        if row is None:
            raise APIError(404, "not_found")
        return dict(row)

    @staticmethod
    def viewer(db, authorization, *, required=False, personal=False):
        if not authorization and not required:
            return None
        scheme, _, token = authorization.partition(" ")
        if scheme.lower() != "bearer" or not TOKEN.fullmatch(token):
            raise APIError(401, "unauthorized")
        row = db.execute(
            """SELECT id, EXISTS (SELECT 1 FROM suspended_profiles WHERE profile = id) AS suspended
               FROM profiles WHERE token_hash = ?""",
            (digest_token(token),),
        ).fetchone()
        if row is None:
            raise APIError(401, "unauthorized")
        if row["suspended"] and not personal:
            if required:
                raise APIError(403, "profile_suspended")
            return None
        return row["id"]

    def create_profile(self, name):
        profile = {"id": uuid4().hex, "name": normalize_name(name, self.name_filter)}
        token = secrets.token_urlsafe(32)
        with self.connect(write=True) as db:
            db.execute("INSERT INTO profiles VALUES (?, ?, ?)", (profile["id"], profile["name"], digest_token(token)))
        return {"profile": profile, "token": token}

    @staticmethod
    def query_builds(db, viewer, *, order, offset=0, profile_id=None, build_id=None):
        # The only SQL fragments selected at runtime come from these constants.
        orders = {
            "new": "builds.created_at DESC, builds.id DESC",
            "top": "score DESC, builds.created_at DESC, builds.id DESC",
        }
        rows = db.execute(
            f"""
            SELECT builds.id, builds.name, builds.code, builds.author, profiles.name AS author_name,
                   builds.created_at, (SELECT count(*) FROM votes WHERE build = builds.id) AS score,
                   EXISTS (SELECT 1 FROM votes WHERE build = builds.id AND voter = ?) AS voted
            FROM builds JOIN profiles ON builds.author = profiles.id
            WHERE builds.hidden = 0
                AND NOT EXISTS (SELECT 1 FROM suspended_profiles WHERE profile = builds.author)
                AND NOT EXISTS (SELECT 1 FROM blocked WHERE viewer = ? AND author = builds.author)
                AND (? IS NULL OR builds.author = ?)
                AND (? IS NULL OR builds.id = ?)
            ORDER BY {orders[order]}
            LIMIT ? OFFSET ?
            """,
            (viewer, viewer, profile_id, profile_id, build_id, build_id, PAGE_SIZE + 1, offset),
        )
        return [
            {
                "id": row["id"],
                "name": row["name"],
                "author": {"id": row["author"], "name": row["author_name"]},
                "code": row["code"],
                "score": row["score"],
                "voted": bool(row["voted"]),
                "createdAt": row["created_at"],
            }
            for row in rows
        ]

    def build(self, db, viewer, build_id):
        matches = self.query_builds(db, viewer, order="new", build_id=build_id)
        if not matches:
            raise APIError(404, "not_found")
        return matches[0]

    def publish(self, db, viewer, payload):
        name = normalize_name(payload.get("name"), self.name_filter)
        code = validate_code(payload.get("code"))
        existing = db.execute(
            "SELECT id, hidden FROM builds WHERE author = ? AND name = ? AND code = ?",
            (viewer, name, code),
        ).fetchone()
        if existing:
            if existing["hidden"]:
                raise APIError(409, "publication_hidden")
            return self.build(db, viewer, existing["id"])
        count = db.execute("SELECT count(*) FROM builds WHERE author = ?", (viewer,)).fetchone()[0]
        if count >= MAX_BUILDS:
            raise APIError(409, "publication_limit")
        build_id = uuid4().hex
        db.execute(
            "INSERT INTO builds (id, author, name, code, created_at) VALUES (?, ?, ?, ?, ?)",
            (build_id, viewer, name, code, int(time.time())),
        )
        return self.build(db, viewer, build_id)

    def set_vote(self, db, viewer, build_id, liked):
        if type(liked) is not bool:
            raise APIError(400, "invalid_vote")
        build = self.build(db, viewer, build_id)
        if build["author"]["id"] == viewer:
            raise APIError(409, "own_publication")
        if liked:
            db.execute("INSERT OR IGNORE INTO votes VALUES (?, ?)", (build_id, viewer))
        else:
            db.execute("DELETE FROM votes WHERE build = ? AND voter = ?", (build_id, viewer))
        return self.build(db, viewer, build_id)

    def handle(self, method, target, token, payload):
        if len(target) > 2_048:
            raise APIError(414, "invalid_path")
        try:
            url = urlsplit(target)
            if url.scheme or url.netloc or url.fragment:
                raise ValueError
            query = parse_qs(url.query, max_num_fields=4, strict_parsing=True, keep_blank_values=True)
        except ValueError:
            raise APIError(400, "invalid_query") from None
        parts = url.path.split("/")[1:]
        if method == "GET" and parts == ["healthz"]:
            with self.connect() as db:
                db.execute("SELECT id FROM profiles LIMIT 1").fetchone()
            return 200, {"status": "ok"}
        if method == "GET" and url.path in PAGES:
            return 200, public_page(url.path, self.support_email)
        if method == "POST" and parts == ["v1", "profile"]:
            version = payload.get("rulesVersion")
            if self.require_rules and (type(version) is not int or version != RULES_VERSION):
                raise APIError(422, "rules_required")
            return 201, self.create_profile(payload.get("name"))
        write = method != "GET"
        with self.connect(write=write) as db:
            personal = parts == ["v1", "me"]
            viewer = self.viewer(db, token, required=write or personal, personal=personal)
            if method == "GET" and len(parts) == 2 and parts[0] == "b" and ID.fullmatch(parts[1]):
                return 200, share_page(self.build(db, viewer, parts[1]))
            if personal:
                if method == "GET":
                    return 200, {"profile": self.profile(db, viewer, allow_suspended=True)}
                if method == "DELETE":
                    db.execute("DELETE FROM profiles WHERE id = ?", (viewer,))
                    return 204, None
            if parts == ["v1", "builds"]:
                if method == "GET":
                    if set(query) - {"sort", "offset"} or any(len(values) != 1 for values in query.values()):
                        raise APIError(400, "invalid_query")
                    sort = query.get("sort", ["top"])[0]
                    offset = query.get("offset", ["0"])[0]
                    if sort not in {"top", "new"} or not re.fullmatch(r"\d{1,5}", offset, flags=re.ASCII):
                        raise APIError(400, "invalid_query")
                    return 200, self.feed(db, viewer, order=sort, offset=int(offset))
                if method == "POST":
                    return 201, {"build": self.publish(db, viewer, payload)}
            if len(parts) >= 3 and parts[0] == "v1" and ID.fullmatch(parts[2]):
                item_id = parts[2]
                tail = parts[3:]
                if parts[1] == "profile":
                    return self.handle_profile(db, method, viewer, item_id, tail, payload, query)
                if parts[1] == "builds":
                    return self.handle_build(db, method, viewer, item_id, tail, payload)
        raise APIError(404, "not_found")

    def feed(self, db, viewer, *, order, offset=0, profile_id=None):
        entries = self.query_builds(db, viewer, order=order, offset=offset, profile_id=profile_id)
        return {
            "builds": entries[:PAGE_SIZE],
            "nextOffset": offset + PAGE_SIZE if len(entries) > PAGE_SIZE else None,
        }

    def handle_profile(self, db, method, viewer, item_id, tail, payload, query):
        profile = self.profile(db, item_id)
        if method == "GET" and not tail:
            offset = query.get("offset", ["0"])
            if set(query) - {"offset"} or len(offset) != 1 or not re.fullmatch(r"[0-9]{1,5}", offset[0]):
                raise APIError(400, "invalid_query")
            feed = self.feed(db, viewer, order="new", offset=int(offset[0]), profile_id=item_id)
            return 200, {"profile": profile, **feed}
        if method == "PUT" and tail == ["block"]:
            blocked = payload.get("blocked")
            if type(blocked) is not bool or item_id == viewer:
                raise APIError(400, "invalid_block")
            if blocked:
                db.execute("INSERT OR IGNORE INTO blocked VALUES (?, ?)", (viewer, item_id))
            else:
                db.execute("DELETE FROM blocked WHERE viewer = ? AND author = ?", (viewer, item_id))
            return 204, None
        raise APIError(404, "not_found")

    def handle_build(self, db, method, viewer, item_id, tail, payload):
        if method == "GET" and not tail:
            return 200, {"build": self.build(db, viewer, item_id)}
        if method == "DELETE" and not tail:
            deleted = db.execute("DELETE FROM builds WHERE id = ? AND author = ?", (item_id, viewer))
            if deleted.rowcount != 1:
                raise APIError(404, "not_found")
            return 204, None
        if method == "PUT" and tail == ["vote"]:
            return 200, {"build": self.set_vote(db, viewer, item_id, payload.get("liked"))}
        if method == "POST" and tail == ["report"]:
            build = self.build(db, viewer, item_id)
            if build["author"]["id"] == viewer:
                raise APIError(409, "own_publication")
            now = int(time.time())
            if db.execute("SELECT 1 FROM reports WHERE build = ? AND reporter = ?", (item_id, viewer)).fetchone():
                return 204, None
            oldest = db.execute(
                """SELECT created_at FROM reports WHERE reporter = ? AND created_at > ?
                   ORDER BY created_at DESC LIMIT 1 OFFSET ?""",
                (viewer, now - 86_400, MAX_REPORTS_PER_DAY - 1),
            ).fetchone()
            if oldest:
                raise APIError(429, "report_limit", retry_after=oldest["created_at"] + 86_400 - now)
            db.execute("INSERT INTO reports VALUES (?, ?, ?)", (item_id, viewer, now))
            return 204, None
        raise APIError(404, "not_found")

    def report_queue(self):
        with self.connect() as db:
            rows = db.execute(
                """
                SELECT builds.id, builds.name, profiles.name AS author, profiles.id AS authorID, count(*) AS reports,
                       min(reports.created_at) AS firstReport
                FROM reports JOIN builds ON reports.build = builds.id
                    JOIN profiles ON builds.author = profiles.id
                WHERE builds.hidden = 0 AND NOT EXISTS
                    (SELECT 1 FROM suspended_profiles WHERE profile = profiles.id)
                GROUP BY builds.id
                ORDER BY reports DESC, firstReport
                """
            )
            return [dict(row) for row in rows]

    def set_hidden(self, build_id, hidden):
        with self.connect(write=True) as db:
            update = db.execute("UPDATE builds SET hidden = ? WHERE id = ?", (hidden, build_id))
            if update.rowcount != 1:
                raise APIError(404, "not_found")
            if not hidden:
                db.execute("DELETE FROM reports WHERE build = ?", (build_id,))

    def set_suspended(self, profile_id, suspended):
        with self.connect(write=True) as db:
            self.profile(db, profile_id, allow_suspended=True)
            if suspended:
                db.execute("INSERT OR IGNORE INTO suspended_profiles VALUES (?)", (profile_id,))
            else:
                db.execute("DELETE FROM suspended_profiles WHERE profile = ?", (profile_id,))

    def backup(self, target):
        target = Path(target)
        try:
            target.touch(mode=0o600, exist_ok=False)
        except FileExistsError:
            raise APIError(409, "backup_exists") from None
        try:
            with self.connect() as db, closing(sqlite3.connect(target)) as backup:
                db.backup(backup)
        except Exception:
            target.unlink(missing_ok=True)
            raise


class RequestLimits:
    windows = {"profile": (20, 3_600), "write": (120, 60), "read": (300, 60)}
    max_clients = 4_096

    def __init__(self, now=time.monotonic):
        self.now = now
        self.requests = OrderedDict()
        self.lock = threading.Lock()

    def check(self, client, method, path):
        route = path.partition("?")[0]
        if method == "GET" and route == "/healthz":
            return
        bucket = "profile" if method == "POST" and route == "/v1/profile" else "read" if method == "GET" else "write"
        count, window = self.windows[bucket]
        key = (client, bucket)
        with self.lock:
            now = self.now()
            history = self.requests.pop(key, deque())
            while history and history[0] <= now - window:
                history.popleft()
            self.requests[key] = history
            if len(self.requests) > self.max_clients:
                self.requests.popitem(last=False)
            if len(history) >= count:
                raise APIError(429, "rate_limit", retry_after=max(1, int(history[0] + window - now + 1)))
            history.append(now)


class GalleryHandler(BaseHTTPRequestHandler):
    server_version = "IskraGallery/1"

    def read_payload(self):
        if self.headers.get("Transfer-Encoding"):
            raise APIError(400, "invalid_length")
        lengths = self.headers.get_all("Content-Length") or []
        if len(lengths) != 1 or not re.fullmatch(r"[0-9]{1,7}", lengths[0]):
            raise APIError(400, "invalid_length")
        length = int(lengths[0])
        if length > MAX_BODY_BYTES:
            raise APIError(413, "body_too_large")
        if self.headers.get_content_type() != "application/json":
            raise APIError(415, "expected_json")
        try:
            raw = self.rfile.read(length)
            if length != len(raw):
                raise ValueError
            payload = json.loads(raw.decode("utf-8"))
        except (ValueError, RecursionError):
            raise APIError(400, "invalid_json") from None
        if not isinstance(payload, dict):
            raise APIError(400, "invalid_json")
        return payload

    def respond(self):
        retry_after = None
        try:
            if self.server.rate_limits and (self.command != "GET" or self.path.partition("?")[0] != "/healthz"):
                client = self.client_address[0]
                if self.server.behind_proxy:
                    try:
                        client = str(ip_address(self.headers.get("X-Iskra-Client-IP", "")))
                    except ValueError:
                        raise APIError(400, "invalid_client") from None
                self.server.rate_limits.check(client, self.command, self.path)
            payload = self.read_payload() if self.command in {"POST", "PUT"} else {}
            status, result = self.server.gallery.handle(
                self.command, self.path, self.headers.get("Authorization", ""), payload
            )
        except APIError as error:
            status, result = error.status, {"error": error.code}
            retry_after = error.retry_after
        except TimeoutError:
            status, result = 408, {"error": "request_timeout"}
        except sqlite3.DatabaseError:
            LOGGER.exception("Database request failed")
            status, result = 503, {"error": "temporarily_unavailable"}
        is_html = isinstance(result, str)
        if is_html:
            data = result.encode("utf-8")
        elif result is not None:
            data = json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        else:
            data = b""
        self.send_response(status, HTTPStatus(status).phrase)
        self.send_header("Content-Type", "text/html; charset=utf-8" if is_html else "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        if retry_after is not None:
            self.send_header("Retry-After", str(retry_after))
        if is_html:
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header(
                "Content-Security-Policy",
                f"default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-{SHARE_SCRIPT_HASH}'; "
                "base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
            )
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if data:
            self.wfile.write(data)

    do_GET = respond
    do_POST = respond
    do_PUT = respond
    do_DELETE = respond

    def log_request(self, code="-", size="-"):
        LOGGER.info("HTTP response %s", code)

    def log_error(self, *args):
        LOGGER.warning("HTTP request rejected")


class GalleryServer(ThreadingHTTPServer):
    request_queue_size = 32

    def __init__(self, address, gallery, *, rate_limits=None, behind_proxy=False):
        self.gallery = gallery
        self.rate_limits = rate_limits
        self.behind_proxy = behind_proxy
        self.workers = threading.BoundedSemaphore(16)
        super().__init__(address, GalleryHandler)

    def get_request(self):
        connection, address = super().get_request()
        connection.settimeout(10)
        return connection, address

    def process_request(self, request, address):
        if not self.workers.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, address)
        except BaseException:
            self.workers.release()
            raise

    def process_request_thread(self, request, address):
        try:
            super().process_request_thread(request, address)
        finally:
            self.workers.release()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--support-email", default=os.environ.get("ISKRA_SUPPORT_EMAIL"))
    parser.add_argument("--blocklist", type=Path, default=DEFAULT_BLOCKLIST)
    parser.add_argument("--require-rules", action="store_true")
    actions = parser.add_subparsers(dest="action", required=True)
    serve = actions.add_parser("serve")
    serve.add_argument("--host", default="127.0.0.1")
    serve.add_argument("--port", type=int, default=8080)
    serve.add_argument("--behind-proxy", action="store_true",
                       help="Use X-Iskra-Client-IP set by a trusted reverse proxy on a private network.")
    actions.add_parser("reports")
    backup = actions.add_parser("backup")
    backup.add_argument("target", type=Path)
    for command in ("hide", "restore"):
        actions.add_parser(command).add_argument("build_id")
    for command in ("suspend", "unsuspend"):
        actions.add_parser(command).add_argument("profile_id")
    args = parser.parse_args()
    if args.support_email and not SUPPORT_EMAIL.fullmatch(args.support_email):
        parser.error("--support-email requires a valid email address")
    try:
        gallery = Gallery(args.db, support_email=args.support_email, blocklist=args.blocklist,
                          require_rules=args.require_rules)
        if args.action == "serve":
            logging.basicConfig(level=logging.INFO)
            with GalleryServer((args.host, args.port), gallery, rate_limits=RequestLimits(),
                               behind_proxy=args.behind_proxy) as server:
                server.serve_forever()
        elif args.action == "reports":
            print(json.dumps(gallery.report_queue(), ensure_ascii=False, indent=2))
        elif args.action == "backup":
            gallery.backup(args.target)
        elif args.action in {"suspend", "unsuspend"}:
            gallery.set_suspended(args.profile_id, args.action == "suspend")
        else:
            gallery.set_hidden(args.build_id, args.action == "hide")
    except APIError as error:
        parser.exit(1, f"{error.code}\n")
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
