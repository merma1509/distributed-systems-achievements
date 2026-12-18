#!/usr/bin/env python3
"""Load-check the /increment endpoint: POST numbers MIN..MAX concurrently.

Usage: URL=http://host/increment MIN=1 MAX=10000 WORKERS=32 ./load.py
Prints one JSON line per request, then a summary line to stderr.
"""
import json
import os
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

URL = os.environ["URL"].rstrip("/")
MIN = int(os.environ.get("MIN", 1))
MAX = int(os.environ.get("MAX", 1000))
WORKERS = int(os.environ.get("WORKERS", 32))


def post(n):
    req = urllib.request.Request(
        URL,
        data=json.dumps({"number": n}).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            body = r.read().decode()
    except urllib.error.HTTPError as e:
        body = e.read().decode()
    except Exception as e:
        return json.dumps({"error": str(e)})
    return body.strip()


def main():
    ok = err = 0
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        for body in ex.map(post, range(MIN, MAX + 1)):
            print(body)
            if '"result"' in body:
                ok += 1
            else:
                err += 1
    print(f"# sent={MAX - MIN + 1} ok={ok} errors={err}", file=sys.stderr)


if __name__ == "__main__":
    main()
