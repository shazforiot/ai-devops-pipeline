"""Shop API: the small app this pipeline builds, scans, reviews and deploys.

Standard library only (no pip install), so the Docker image stays tiny.
  GET /              home page (shows the running version)
  GET /api/products  products from the SQLite database
  GET /healthz       health check used by Kubernetes
  GET /version       version + git commit of the running image

Settings (environment variables):
  SHOP_DB_PATH   REQUIRED. Where the SQLite file lives. Kubernetes sets it in k8s/app/deployment.yaml.
  APP_VERSION    shown on the home page (CI sets it to the git commit)
  PORT           default 8080
"""
import json
import os
import sqlite3
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = os.environ.get("APP_VERSION", "dev")
PORT = int(os.environ.get("PORT", "8080"))
PRODUCTS = [("Mechanical keyboard", 89.0), ("Wireless mouse", 29.0), ("4K monitor", 329.0), ("USB-C dock", 119.0)]


def log(level, msg, **fields):
    """One JSON line per event on stdout: kubectl logs (and the AI doctor) read these."""
    print(json.dumps({"level": level, "msg": msg, **fields}), flush=True)


def open_db(path):
    """Create the database on first start and seed a few products."""
    db = sqlite3.connect(path, check_same_thread=False)
    db.execute("CREATE TABLE IF NOT EXISTS products (id INTEGER PRIMARY KEY, name TEXT NOT NULL, price REAL NOT NULL)")
    if db.execute("SELECT COUNT(*) FROM products").fetchone()[0] == 0:
        db.executemany("INSERT INTO products (name, price) VALUES (?, ?)", PRODUCTS)
        db.commit()
    return db


def products(db):
    rows = db.execute("SELECT id, name, price FROM products ORDER BY id").fetchall()
    return [{"id": i, "name": n, "price": p} for i, n, p in rows]


HOME = """<!doctype html><title>Shop API</title>
<body style="font-family:system-ui;max-width:620px;margin:60px auto;line-height:1.6;color:#1b1a18;background:#f4f1ea">
<h1>Shop API</h1><p>Deployed by GitHub Actions + Argo CD.</p>
<p>Version: <b>%s</b></p>
<ul><li><a href="/api/products">/api/products</a></li><li><a href="/version">/version</a></li><li><a href="/healthz">/healthz</a></li></ul>
</body>"""


def make_handler(db):
    class Handler(BaseHTTPRequestHandler):
        server_version = "shop-api/" + VERSION

        def log_message(self, *args):        # use our JSON log instead of the default access log
            pass

        def send(self, status, body, ctype="application/json"):
            data = body.encode()
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path == "/":
                self.send(200, HOME % VERSION, "text/html")
            elif self.path == "/api/products":
                self.send(200, json.dumps({"products": products(db)}))
            elif self.path == "/healthz":
                self.send(200, '{"status":"ok"}')
            elif self.path == "/version":
                self.send(200, json.dumps({"version": VERSION}))
            else:
                self.send(404, '{"error":"not found"}')
            log("info", "request", path=self.path)

    return Handler


def main():
    db_path = os.environ.get("SHOP_DB_PATH")
    if not db_path:
        # Fail fast with a clear message: this is exactly what the AI doctor will read in the logs.
        log("error", "missing required setting SHOP_DB_PATH", hint="set SHOP_DB_PATH in k8s/app/deployment.yaml")
        sys.exit(1)
    db = open_db(db_path)
    log("info", "shop-api started", port=PORT, version=VERSION, db=db_path)
    ThreadingHTTPServer(("0.0.0.0", PORT), make_handler(db)).serve_forever()


if __name__ == "__main__":
    main()
