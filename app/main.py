import os
from contextlib import asynccontextmanager

import psycopg
from fastapi import FastAPI, HTTPException
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

SITE_NAME = os.getenv("SITE_NAME", "local")
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://app:app@localhost:5432/app")

pool: ConnectionPool


def is_replica(conn) -> bool:
    return conn.execute("SELECT pg_is_in_recovery() AS r").fetchone()["r"]


def ensure_schema() -> None:
    with pool.connection(timeout=2) as conn:
        if is_replica(conn):
            return
        conn.execute(
            "CREATE TABLE IF NOT EXISTS items ("
            " id SERIAL PRIMARY KEY,"
            " name TEXT NOT NULL,"
            " site TEXT NOT NULL,"
            " created_at TIMESTAMPTZ NOT NULL DEFAULT now())"
        )


@asynccontextmanager
async def lifespan(_: FastAPI):
    global pool
    pool = ConnectionPool(
        DATABASE_URL,
        min_size=1,
        max_size=5,
        open=False,
        check=ConnectionPool.check_connection,
        kwargs={"row_factory": dict_row},
    )
    pool.open(wait=False)
    try:
        ensure_schema()
    except (psycopg.Error, TimeoutError):
        pass
    yield
    pool.close()


app = FastAPI(title="hybrid-app", version="0.1.0", lifespan=lifespan)


class ItemIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)


@app.get("/healthz")
def healthz():
    return {"status": "ok", "site": SITE_NAME}


@app.get("/readyz")
def readyz():
    try:
        with pool.connection(timeout=2) as conn:
            role = "replica" if is_replica(conn) else "primary"
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc
    return {"status": "ready", "site": SITE_NAME, "db_role": role}


@app.get("/")
def root():
    info = {"service": "hybrid-app", "site": SITE_NAME}
    try:
        with pool.connection(timeout=2) as conn:
            info["db_role"] = "replica" if is_replica(conn) else "primary"
    except (psycopg.Error, TimeoutError):
        info["db_role"] = "unavailable"
    return info


@app.get("/api/items")
def list_items(q: str | None = None):
    sql = "SELECT id, name, site, created_at FROM items"
    params: tuple = ()
    if q:
        sql += " WHERE name ILIKE %s"
        params = (f"%{q}%",)
    sql += " ORDER BY id"
    try:
        with pool.connection(timeout=2) as conn:
            return {"site": SITE_NAME, "items": conn.execute(sql, params).fetchall()}
    except psycopg.errors.UndefinedTable:
        return {"site": SITE_NAME, "items": []}
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc


@app.post("/api/items", status_code=201)
def create_item(item: ItemIn):
    try:
        ensure_schema()
        with pool.connection(timeout=2) as conn:
            row = conn.execute(
                "INSERT INTO items (name, site) VALUES (%s, %s) RETURNING id, name, site, created_at",
                (item.name, SITE_NAME),
            ).fetchone()
    except psycopg.errors.ReadOnlySqlTransaction as exc:
        raise HTTPException(status_code=503, detail="site is a read-only replica") from exc
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc
    return row
