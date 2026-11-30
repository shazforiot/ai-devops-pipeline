"""Unit tests. CI runs them with:  python -m unittest discover -s app -v"""
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.request
from http.server import ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(__file__))
import app  # noqa: E402


class ShopTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.db = app.open_db(os.path.join(cls.tmp.name, "shop.db"))
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), app.make_handler(cls.db))
        cls.url = "http://127.0.0.1:%d" % cls.server.server_address[1]
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.db.close()
        cls.tmp.cleanup()

    def get(self, path):
        try:
            with urllib.request.urlopen(self.url + path) as r:
                return r.status, r.read().decode()
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode()

    def test_products_are_seeded(self):
        status, body = self.get("/api/products")
        self.assertEqual(status, 200)
        self.assertEqual(len(json.loads(body)["products"]), 4)

    def test_seed_runs_only_once(self):
        app.open_db(os.path.join(self.tmp.name, "shop.db"))
        self.assertEqual(len(app.products(self.db)), 4)

    def test_health(self):
        self.assertEqual(self.get("/healthz"), (200, '{"status":"ok"}'))

    def test_unknown_path_is_404(self):
        self.assertEqual(self.get("/nope")[0], 404)

    def test_missing_db_setting_fails_fast(self):
        env = {k: v for k, v in os.environ.items() if k != "SHOP_DB_PATH"}
        r = subprocess.run([sys.executable, app.__file__], env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 1)
        self.assertIn("SHOP_DB_PATH", r.stdout)


if __name__ == "__main__":
    unittest.main()
