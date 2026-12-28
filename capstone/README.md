# Vulnerability Isolation with Nuclei

Twelve focused [Nuclei](https://github.com/projectdiscovery/nuclei) templates for common web misconfigurations, each tested against a vulnerable server and against servers that should produce no findings.

This began as a senior capstone (CIS 468, Grand Valley State University, Fall 2025) by Ahmed Said, Caleb Kipp and Brendan Clancy, with Trust Anchor as the industry partner. The [report](Capstone%20Report.pdf) and [poster](Capstone%20Poster.pdf) cover that project.

> **About the files in `templates/`:** the 2025 template files are not in this repository. These are new versions, rebuilt in December 2026 from the capstone's template list. They are not the files delivered to Trust Anchor, and Trust Anchor has not reviewed them. The tests and sample output below belong to the rebuilt versions only.

## The problem

By default, Nuclei runs its whole public library of more than 8,000 templates. The capstone report describes what that meant for Trust Anchor: scans that took hours and returned thousands of findings, most of them low severity. The capstone narrowed the scan to twelve checks the partner cared about.

## Templates

| Template | What it reports | Severity |
|---|---|---|
| `ta-missing-security-headers` | Missing CSP, framing, content type or referrer headers | Medium |
| `ta-openapi-exposed` | OpenAPI or Swagger definition readable without signing in | Medium |
| `ta-cors-wildcard-cred` | Any origin allowed together with credentials | High |
| `ta-open-redirect` | Redirect parameter that accepts an outside site | Medium |
| `ta-http-to-https` | No redirect to HTTPS, or no HSTS header | Medium |
| `ta-s3-public-and-cors` | Bucket that anyone can list, and whether CORS is open too | High |
| `ta-exposed-git-and-sourcemaps` | Readable `.git` directory or JavaScript source maps | High |
| `ta-webhook-signature-missing` | Webhook that accepts unsigned and falsely signed events | High |
| `ta-rate-limiting-missing` | Sign-in endpoint with no limit after twelve failures | Medium |
| `ta-exposed-dotenv` | Downloadable `.env` or config file holding credentials | Critical |
| `ta-admin-internal-endpoints` | Admin or internal page that opens without signing in | High |
| `ta-graphql-introspection` | GraphQL endpoint that returns its schema | Medium |

## Quick start

You need Python 3 and Go. From this folder:

```bash
go install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@v3.11.1

# Terminal 1: a local server with every weakness, listening on 127.0.0.1 only
python3 tests/target.py

# Terminal 2
nuclei -t templates/ -u http://127.0.0.1:8080 -no-interactsh
```

If `nuclei` isn't found, add Go's bin folder to your path: `export PATH="$PATH:$(go env GOPATH)/bin"`.

Part of the output:

```
[ta-exposed-dotenv:setting] [http] [critical] http://127.0.0.1:8080/.env ["DB_PASSWORD"]
[ta-cors-wildcard-cred:reflected-origin] [http] [high] http://127.0.0.1:8080/
[ta-exposed-git-and-sourcemaps:git-directory] [http] [high] http://127.0.0.1:8080/.git/config
[ta-webhook-signature-missing] [http] [high] http://127.0.0.1:8080/api/webhook
[ta-rate-limiting-missing] [http] [medium] http://127.0.0.1:8080/api/login
[ta-graphql-introspection] [http] [medium] http://127.0.0.1:8080/graphql
```

To report only High and Critical findings, add `-severity high,critical`.

**Only scan systems you own or have written permission to test.** Two templates, webhook and rate limiting, send POST requests that a server may act on or log. Leave them out with `-exclude-tags intrusive`.

## Tests

```bash
python3 -m unittest discover -s tests -v
```

The tests need `openssl` as well as Nuclei. They start local servers and check the exact findings from each:

- **Vulnerable:** all twelve templates must report the weakness.
- **Hardened:** the same endpoints set up correctly. No findings allowed.
- **Decoy:** a server that returns 200 for every path, repeats request bodies, shows an admin login page and allows public CORS without credentials. No findings allowed.

The decoy exists because a check that looks only at the status code would report almost everything on a site like that.

## Limits

- The tests use small local servers, not real products. Expect to tune paths for a real application.
- The S3 template expects a bucket address as its target. It was tested against a copy of the S3 listing response, not a live bucket.
- The rate limit template sends twelve attempts, so it misses limits set higher than that.
- A webhook that answers 200 first and verifies later will be reported. Confirm by hand.
- The HTTPS template sees only the address you give it. Scan both `http://` and `https://`.

## Capstone results

These figures come from the 2025 project report and describe the original templates. They have not been measured again.

| | Full template library | Twelve templates |
|---|---|---|
| Templates run | More than 8,000 | 12 |
| Average scan time | Hours | Under 12 minutes |
| Findings per engagement | Thousands | Fewer than 5 |

The team worked in five Scrum sprints from September to November 2025, and gave Trust Anchor the templates on an AWS EC2 instance along with documentation.

## Next step

Turn Nuclei's JSON output into a short report for readers who don't use the tool. The capstone report suggested this as future work.

## Credits

- Capstone team: Ahmed Said, Caleb Kipp, Brendan Clancy
- Trust Anchor: Pankaj Dubey and Chintan Patel, for guidance, AWS access and test targets
- Professor Vinay Bhatia, course instructor
- [Nuclei](https://github.com/projectdiscovery/nuclei) by ProjectDiscovery

The MIT license in this folder covers `templates/` and `tests/`. The report and poster belong to the capstone team.
