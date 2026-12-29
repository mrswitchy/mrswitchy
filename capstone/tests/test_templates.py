"""Runs every template against the local servers in target.py.

Usage: python3 -m unittest discover -s tests -v   (from the capstone folder)
Needs nuclei and openssl on PATH.
"""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import target

TEMPLATES = Path(__file__).parent.parent / "templates"

# What each template must report on the vulnerable HTTP server. An empty
# string is a template that has one unnamed check.
EXPECTED = {
    "ta-missing-security-headers": {
        "content-security-policy", "x-frame-options", "x-content-type-options", "referrer-policy"},
    "ta-openapi-exposed": {""},
    "ta-cors-wildcard-cred": {"reflected-origin"},
    "ta-open-redirect": {""},
    "ta-http-to-https": {"no-https-redirect"},
    "ta-s3-public-and-cors": {"public-listing", "public-listing-with-open-cors"},
    "ta-exposed-git-and-sourcemaps": {"git-directory", "source-map"},
    "ta-webhook-signature-missing": {""},
    "ta-rate-limiting-missing": {""},
    "ta-exposed-dotenv": {""},
    "ta-admin-internal-endpoints": {"admin-page", "spring-actuator"},
    "ta-graphql-introspection": {""},
}


def scan(url):
    """Return {template id: set of matcher names} and the raw results."""
    result = subprocess.run(
        ["nuclei", "-t", str(TEMPLATES), "-u", url, "-jsonl", "-silent",
         "-disable-update-check", "-no-interactsh", "-no-mhe", "-no-stdin"],
        stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=180, check=True)
    found, rows = {}, [json.loads(line) for line in result.stdout.splitlines() if line.strip()]
    for row in rows:
        found.setdefault(row["template-id"], set()).add(row.get("matcher-name", ""))
    return found, rows


class TemplateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cert = str(Path(cls.tmp.name) / "cert.pem")
        subprocess.run(
            ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
             "-subj", "/CN=localhost", "-keyout", cert, "-out", cert + ".crt"],
            check=True, capture_output=True)
        with open(cert, "a") as out:
            out.write(Path(cert + ".crt").read_text())
        cls.cert = cert

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def run_against(self, handler, cert=None):
        server = target.start(handler, cert)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return scan(server.url)

    def test_every_template_has_an_expectation(self):
        self.assertEqual({path.stem for path in TEMPLATES.glob("*.yaml")}, set(EXPECTED))

    def test_vulnerable_server_triggers_every_template(self):
        found, rows = self.run_against(target.Vulnerable)
        for template, names in EXPECTED.items():
            with self.subTest(template=template):
                self.assertEqual(found.get(template, set()), names)
        with self.subTest("credential values are not extracted"):
            settings = [r["extracted-results"] for r in rows if r["template-id"] == "ta-exposed-dotenv"]
            self.assertEqual(settings, [["DB_PASSWORD"]])

    def test_https_without_hsts_is_reported(self):
        found, _ = self.run_against(target.Vulnerable, self.cert)
        self.assertEqual(found.get("ta-http-to-https"), {"no-hsts"})

    def test_hardened_https_server_is_clean(self):
        self.assertEqual(self.run_against(target.Hardened, self.cert)[0], {})

    def test_hardened_http_server_is_clean(self):
        self.assertEqual(self.run_against(target.Hardened)[0], {})

    def test_decoy_server_is_clean(self):
        self.assertEqual(self.run_against(target.Decoy, self.cert)[0], {})


if __name__ == "__main__":
    unittest.main()
