"""
Achievement #2 - level 3 implementation.
3-tier service: CLIENT -> WEB-SERVER -> APP-SERVER -> DATABASE.

POST /increment {"number": n} -> {"result": n+1}
  - 409 if n was already processed          (error in response + stdout log)
  - 409 if n is 1 less than a processed num (error in response + stdout log)

Config via environment (Docker homework requirement):
  DATABASE_URL   e.g. postgresql://user:pass@host:5432/db
  DB_RETRY_SEC   seconds between connect retries (default 2)
"""
import os
import sys
import time
import logging

import psycopg
from fastapi import FastAPI
from pydantic import BaseModel, Field

logging.basicConfig(
    stream=sys.stdout,
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
log = logging.getLogger("increment")

DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://app:app@localhost:5432/appdb"
)
DB_RETRY_SEC = float(os.environ.get("DB_RETRY_SEC", "2"))

app = FastAPI(title="Increment API")
conn = None


class Request(BaseModel):
    number: int = Field(ge=0, description="natural number 0..N")


def connect():
    global conn
    while True:
        try:
            conn = psycopg.connect(DATABASE_URL, autocommit=True)
            conn.execute(
                "CREATE TABLE IF NOT EXISTS processed_numbers("
                "  number BIGINT PRIMARY KEY CHECK (number >= 0))"
            )
            log.info("connected to database")
            return
        except Exception as e:
            log.error("db connect failed: %s; retry in %ss", e, DB_RETRY_SEC)
            time.sleep(DB_RETRY_SEC)


@app.on_event("startup")
def startup():
    connect()


def db():
    global conn
    if conn is None or conn.closed:
        connect()
    return conn


def exists(n: int) -> bool:
    return db().execute(
        "SELECT EXISTS(SELECT 1 FROM processed_numbers WHERE number=%s)", (n,)
    ).fetchone()[0]


@app.post("/increment")
def increment(req: Request):
    n = req.number
    try:
        if exists(n):
            log.error("rejected: number %d already processed", n)
            return resp(409, error=f"number {n} already processed")
        if exists(n + 1):
            log.error("rejected: %d is 1 less than processed %d", n, n + 1)
            return resp(
                409,
                error=f"{n} is 1 less than already processed number {n + 1}",
            )
        db().execute("INSERT INTO processed_numbers(number) VALUES (%s)", (n,))
    except psycopg.errors.IntegrityError:
        log.error("rejected: number %d already processed (race)", n)
        return resp(409, error=f"number {n} already processed")
    log.info("processed %d -> %d", n, n + 1)
    return {"result": n + 1}


def resp(code: int, **body):
    from fastapi.responses import JSONResponse
    return JSONResponse(status_code=code, content=body)


@app.get("/health")
def health():
    try:
        db().execute("SELECT 1")
        return {"status": "ok"}
    except Exception as e:
        return resp(503, status="db down", detail=str(e))
