import base64
from concurrent.futures import ThreadPoolExecutor
import http.client
import json
from pathlib import Path
import sqlite3
import tempfile
import threading
import unittest

from gallery import (
    APIError, Gallery, GalleryServer, MAX_BODY_BYTES, MAX_REPORTS_PER_DAY,
    PAGE_SIZE, RequestLimits, digest_token,
)
from policy import RULES_VERSION


def workshop_code():
    data = {
        "base": "iskra",
        "parts": {"legs": {"rank": 3, "branch": "A"}},
        "slots": {"armR": {"id": "blaster", "stage": 2, "level": 4}},
        "path": "A",
    }
    return "build=" + base64.urlsafe_b64encode(json.dumps(data).encode("utf-8")).decode("ascii").rstrip("=")


class GalleryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory()
        cls.db = Path(cls.directory.name) / "gallery.sqlite"
        cls.gallery = Gallery(cls.db)
        cls.server = GalleryServer(("127.0.0.1", 0), cls.gallery)
        cls.worker = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.worker.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.worker.join()
        cls.directory.cleanup()

    def setUp(self):
        with self.gallery.connect(write=True) as db:
            db.execute("DELETE FROM profiles")

    def request(self, method, route, payload=None, token=None, headers=None):
        if isinstance(payload, dict):
            payload = json.dumps(payload).encode("utf-8")
        headers = {"Content-Type": "application/json", **(headers or {})}
        if token:
            headers["Authorization"] = "Bearer " + token
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=3)
        try:
            connection.request(method, route, body=payload, headers=headers)
            response = connection.getresponse()
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            if response.status == 429:
                self.assertGreater(int(response.getheader("Retry-After")), 0)
            body = response.read()
            if response.getheader("Content-Type").startswith("text/html"):
                self.assertIn("frame-ancestors 'none'", response.getheader("Content-Security-Policy"))
                return response.status, body.decode("utf-8")
            return response.status, json.loads(body) if body else None
        finally:
            connection.close()

    def profile(self, name="Пилот"):
        status, result = self.request("POST", "/v1/profile", {"name": name})
        self.assertEqual(status, 201, result)
        return result["profile"], result["token"]

    def publish(self, token, name="Летучий Бастион"):
        payload = {"name": name, "code": workshop_code()}
        status, result = self.request("POST", "/v1/builds", payload, token)
        self.assertEqual(status, 201, result)
        return result["build"]

    def test_guest_can_browse_profile_and_blueprint(self):
        author, token = self.profile()
        build = self.publish(token)
        status, feed = self.request("GET", "/v1/builds")
        self.assertEqual(status, 200)
        self.assertEqual(feed, {"builds": [build], "nextOffset": None})
        status, detail = self.request("GET", f"/v1/profile/{author['id']}")
        self.assertEqual(status, 200)
        self.assertEqual(detail["profile"], author)
        self.assertEqual(detail["builds"], [build])
        self.assertEqual(self.request("GET", f"/v1/builds/{build['id']}"), (200, {"build": build}))
        self.assertEqual(build["code"], workshop_code())

    def test_authentication_and_owner_delete(self):
        _, author_token = self.profile()
        _, visitor_token = self.profile()
        payload = {"name": "Сборка", "code": workshop_code()}
        self.assertEqual(self.request("POST", "/v1/builds", payload)[0], 401)
        self.assertEqual(self.request("POST", "/v1/builds", payload, "a" * 43)[0], 401)
        build = self.publish(author_token)
        route = f"/v1/builds/{build['id']}"
        self.assertEqual(self.request("DELETE", route, token=visitor_token)[0], 404)
        self.assertEqual(self.request("DELETE", route, token=author_token), (204, None))
        self.assertEqual(self.request("GET", route)[0], 404)

    def test_idempotent_concurrent_votes_and_rank(self):
        _, author = self.profile()
        _, voter = self.profile()
        build = self.publish(author, "Бастион")
        other = self.publish(author, "Ракета")
        vote_route = f"/v1/builds/{build['id']}/vote"
        self.assertEqual(self.request("PUT", vote_route, {"liked": True}, author)[0], 409)
        with ThreadPoolExecutor(max_workers=6) as workers:
            results = list(workers.map(lambda _: self.request("PUT", vote_route, {"liked": True}, voter), range(6)))
        self.assertTrue(all(status == 200 and data["build"]["score"] == 1 for status, data in results))
        _, ranked = self.request("GET", "/v1/builds?sort=top", token=voter)
        self.assertEqual([item["id"] for item in ranked["builds"]], [build["id"], other["id"]])
        self.assertTrue(ranked["builds"][0]["voted"])
        self.assertFalse(ranked["builds"][1]["voted"])
        _, update = self.request("PUT", vote_route, {"liked": False}, voter)
        self.assertEqual(update["build"]["score"], 0)
        self.assertFalse(update["build"]["voted"])

    def test_report_queue_hide_restore_and_viewer_block(self):
        author, author_token = self.profile()
        _, visitor = self.profile()
        build = self.publish(author_token)
        route = f"/v1/builds/{build['id']}"
        for _ in range(2):
            self.assertEqual(self.request("POST", route + "/report", {}, visitor), (204, None))
        self.assertEqual(self.gallery.report_queue()[0]["reports"], 1)
        self.gallery.set_hidden(build["id"], True)
        self.assertEqual(self.request("GET", route)[0], 404)
        self.assertEqual(self.request("GET", "/v1/builds")[1]["builds"], [])
        self.gallery.set_hidden(build["id"], False)
        self.assertEqual(self.gallery.report_queue(), [])
        block = f"/v1/profile/{author['id']}/block"
        self.assertEqual(self.request("PUT", block, {"blocked": True}, visitor), (204, None))
        self.assertEqual(self.request("GET", route, token=visitor)[0], 404)
        self.assertEqual(self.request("GET", "/v1/builds", token=visitor)[1]["builds"], [])
        self.assertEqual(self.request("GET", route)[0], 200)
        self.assertEqual(self.request("PUT", block, {"blocked": False}, visitor), (204, None))
        self.assertEqual(self.request("GET", route, token=visitor)[0], 200)

    def test_profile_deletion_revokes_token_and_removes_votes_and_builds(self):
        author, author_token = self.profile()
        _, other_token = self.profile()
        build = self.publish(author_token)
        other = self.publish(other_token)
        self.request("PUT", f"/v1/builds/{other['id']}/vote", {"liked": True}, author_token)
        self.assertEqual(self.request("DELETE", "/v1/me", token=author_token), (204, None))
        self.assertEqual(self.request("GET", "/v1/me", token=author_token)[0], 401)
        self.assertEqual(self.request("GET", f"/v1/profile/{author['id']}")[0], 404)
        self.assertEqual(self.request("GET", f"/v1/builds/{build['id']}")[0], 404)
        self.assertEqual(self.request("GET", f"/v1/builds/{other['id']}")[1]["build"]["score"], 0)

    def test_publishing_same_blueprint_again_reuses_publication(self):
        _, token = self.profile()
        initial = self.publish(token)
        self.assertEqual(self.publish(token), initial)
        self.assertEqual(self.request("GET", "/v1/builds")[1]["builds"], [initial])
        self.gallery.set_hidden(initial["id"], True)
        payload = {"name": initial["name"], "code": initial["code"]}
        self.assertEqual(
            self.request("POST", "/v1/builds", payload, token), (409, {"error": "publication_hidden"})
        )

    def test_invalid_input_and_limits(self):
        self.assertEqual(self.request("POST", "/v1/profile", {"name": " "})[0], 400)
        self.assertEqual(self.request("POST", "/v1/profile", b"[" * 4_000)[0], 400)
        self.assertEqual(self.request("POST", "/v1/profile", b"X" * (MAX_BODY_BYTES + 1))[0], 413)
        _, token = self.profile()
        self.assertEqual(self.request("POST", "/v1/builds", {"name": "Сборка", "code": "build=abc"}, token)[0], 400)
        self.assertEqual(self.request("GET", "/v1/builds?sort=top&sort=new")[0], 400)
        self.assertEqual(self.request("GET", "/v1/builds?offset=0x40")[0], 400)
        self.assertEqual(self.request("GET", "/v1/builds?offset=-1")[0], 400)

    def test_pagination_has_stable_tie_order(self):
        author, token = self.profile()
        for index in range(PAGE_SIZE + 1):
            self.publish(token, f"Сборка {index}")
        for path in ("/v1/builds", f"/v1/profile/{author['id']}"):
            _, beginning = self.request("GET", path)
            self.assertEqual(len(beginning["builds"]), PAGE_SIZE)
            self.assertEqual(beginning["nextOffset"], PAGE_SIZE)
            _, end = self.request("GET", f"{path}?offset={PAGE_SIZE}")
            self.assertEqual(len(end["builds"]), 1)
            self.assertIsNone(end["nextOffset"])
            self.assertNotIn(end["builds"][0]["id"], {item["id"] for item in beginning["builds"]})

    def test_persistence_stores_only_token_digest(self):
        author, token = self.profile()
        build = self.publish(token)
        with sqlite3.connect(self.db) as db:
            value = db.execute("SELECT token_hash FROM profiles").fetchone()[0]
        self.assertEqual(value, digest_token(token))
        reopened = Gallery(self.db)
        self.assertEqual(reopened.handle("GET", "/v1/me", "Bearer " + token, {}), (200, {"profile": author}))
        self.assertEqual(reopened.handle("GET", f"/v1/builds/{build['id']}", "", {}), (200, {"build": build}))

    def test_share_page_escapes_names_and_follows_moderation(self):
        author, token = self.profile('Пилот "<Бастион>"')
        build = self.publish(token, "<Ракета> & «Искра»")
        route = f"/b/{build['id']}"
        status, html = self.request("GET", route)
        self.assertEqual(status, 200)
        self.assertNotIn("<Ракета>", html)
        self.assertNotIn("<Бастион>", html)
        self.assertIn("&lt;Ракета&gt; &amp; «Искра»", html)
        self.assertIn("&quot;&lt;Бастион&gt;&quot;", html)
        self.assertIn("iskra://build/" + build["id"], html)
        self.assertIn(workshop_code(), html)
        _, visitor = self.profile()
        self.request("PUT", f"/v1/profile/{author['id']}/block", {"blocked": True}, visitor)
        self.assertEqual(self.request("GET", route, token=visitor)[0], 404)
        self.gallery.set_hidden(build["id"], True)
        self.assertEqual(self.request("GET", route)[0], 404)

    def test_public_pages_and_database_health(self):
        for route, title in (
            ("/privacy", "Конфиденциальность «Искры»"),
            ("/support", "Поддержка «Искры»"),
            ("/rules", "Правила галереи «Искры»"),
        ):
            status, html = self.request("GET", route)
            self.assertEqual(status, 200)
            self.assertIn(title, html)
        self.assertEqual(self.request("GET", "/healthz"), (200, {"status": "ok"}))
        with tempfile.TemporaryDirectory() as directory:
            broken = Path(directory) / "missing.sqlite"
            gallery = Gallery(broken)
            broken.unlink()
            with self.assertRaises(sqlite3.DatabaseError):
                gallery.handle("GET", "/healthz", "", {})

    def test_release_requires_rule_acceptance_and_filters_names(self):
        release = Gallery(self.db, require_rules=True, support_email="support@example.org")
        for body in ({"name": "Пилот"}, {"name": "Пилот", "rulesVersion": True}):
            with self.assertRaises(APIError) as rejected:
                release.handle("POST", "/v1/profile", "", body)
            self.assertEqual(rejected.exception.code, "rules_required")
        payload = {"name": "Пилот", "rulesVersion": RULES_VERSION}
        status, receipt = release.handle("POST", "/v1/profile", "", payload)
        self.assertEqual(status, 201)
        self.assertIn('href="mailto:support@example.org"', release.handle("GET", "/support", "", {})[1])
        payload["name"] = " Пилот ＦＵＣＫ "
        with self.assertRaises(APIError) as rejected:
            release.handle("POST", "/v1/profile", "", payload)
        self.assertEqual(rejected.exception.code, "name_moderation")
        token = receipt["token"]
        response = self.request("POST", "/v1/builds", {"name": "Пилот, FUCK!", "code": workshop_code()}, token)
        self.assertEqual(response, (422, {"error": "name_moderation"}))

    def test_daily_report_limit_keeps_repeated_request_idempotent(self):
        _, owner = self.profile()
        _, reporter = self.profile()
        routes = []
        for index in range(MAX_REPORTS_PER_DAY + 1):
            record = self.publish(owner, f"Деталь {index}")
            routes.append(f"/v1/builds/{record['id']}/report")
        self.assertEqual(self.request("POST", routes[0], {}, owner)[0], 409)
        for route in routes[:-1]:
            self.assertEqual(self.request("POST", route, {}, reporter)[0], 204)
        self.assertEqual(self.request("POST", routes[0], {}, reporter)[0], 204)
        self.assertEqual(self.request("POST", routes[-1], {}, reporter), (429, {"error": "report_limit"}))

    def test_suspension_applies_to_feed_and_direct_links_without_preventing_deletion(self):
        owner, owner_token = self.profile()
        _, reporter = self.profile()
        build = self.publish(owner_token)
        route = f"/v1/builds/{build['id']}"
        self.assertEqual(self.request("POST", route + "/report", {}, reporter)[0], 204)
        self.assertEqual(self.gallery.report_queue()[0]["authorID"], owner["id"])
        self.gallery.set_suspended(owner["id"], True)
        self.assertEqual(self.request("GET", "/v1/builds")[1]["builds"], [])
        self.assertEqual(self.request("GET", route)[0], 404)
        self.assertEqual(self.request("GET", f"/b/{build['id']}")[0], 404)
        self.assertEqual(self.request("GET", f"/v1/profile/{owner['id']}")[0], 404)
        response = self.request("POST", "/v1/builds", {"name": "Сборка", "code": workshop_code()}, owner_token)
        self.assertEqual(response, (403, {"error": "profile_suspended"}))
        self.assertEqual(self.request("GET", "/v1/me", token=owner_token), (200, {"profile": owner}))
        self.gallery.set_suspended(owner["id"], False)
        self.assertEqual(self.request("GET", route)[0], 200)
        self.gallery.set_suspended(owner["id"], True)
        self.assertEqual(self.request("DELETE", "/v1/me", token=owner_token), (204, None))

    def test_backup_copies_live_database_without_overwriting_existing_file(self):
        owner, token = self.profile("Пилот для копии")
        build = self.publish(token)
        with tempfile.TemporaryDirectory() as directory:
            backup = Path(directory) / "backup.sqlite"
            self.gallery.backup(backup)
            clone = Gallery(backup)
            self.assertEqual(clone.handle("GET", "/v1/me", "Bearer " + token, {}), (200, {"profile": owner}))
            self.assertEqual(clone.handle("GET", f"/v1/builds/{build['id']}", "", {}), (200, {"build": build}))
            with self.assertRaises(APIError) as rejected:
                self.gallery.backup(backup)
            self.assertEqual(rejected.exception.code, "backup_exists")

    def test_ip_limit_uses_distinct_buckets_and_expires(self):
        tick = [0]
        limiter = RequestLimits(now=lambda: tick[0])
        limiter.windows = {"profile": (1, 60), "write": (1, 60), "read": (1, 60)}
        for _ in range(2):
            limiter.check("192.0.2.1", "GET", "/healthz")
        limiter.check("192.0.2.1", "POST", "/v1/profile")
        with self.assertRaises(APIError) as rejected:
            limiter.check("192.0.2.1", "POST", "/v1/profile")
        self.assertEqual(rejected.exception.status, 429)
        self.assertGreater(rejected.exception.retry_after, 0)
        limiter.check("192.0.2.1", "GET", "/v1/builds?sort=top")
        limiter.check("192.0.2.2", "POST", "/v1/profile")
        tick[0] += 60
        limiter.check("192.0.2.1", "POST", "/v1/profile")

    def test_proxy_mode_health_and_http_rate_limit(self):
        limiter = RequestLimits()
        limiter.windows = {"profile": (1, 60), "write": (1, 60), "read": (1, 60)}
        self.addCleanup(setattr, self.server, "rate_limits", self.server.rate_limits)
        self.addCleanup(setattr, self.server, "behind_proxy", self.server.behind_proxy)
        self.server.rate_limits = limiter
        self.server.behind_proxy = True
        self.assertEqual(self.request("GET", "/healthz"), (200, {"status": "ok"}))
        self.assertEqual(self.request("GET", "/v1/builds"), (400, {"error": "invalid_client"}))
        forwarded = {"X-Iskra-Client-IP": "192.0.2.3"}
        self.assertEqual(self.request("GET", "/v1/builds", headers=forwarded)[0], 200)
        self.assertEqual(self.request("GET", "/v1/builds", headers=forwarded), (429, {"error": "rate_limit"}))


if __name__ == "__main__":
    unittest.main()
