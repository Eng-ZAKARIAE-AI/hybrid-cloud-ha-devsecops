# Read environment variables that configure which site and database to use.
import os
# Import the decorator used to manage application startup and shutdown.
from contextlib import asynccontextmanager

# Import the PostgreSQL driver and its database exception types.
import psycopg
# Import FastAPI's application and HTTP error response helpers.
from fastapi import FastAPI, HTTPException
# Use dictionary-shaped rows so database columns can be accessed by name.
from psycopg.rows import dict_row
# Import the connection pool used to reuse PostgreSQL connections.
from psycopg_pool import ConnectionPool
# Import Pydantic helpers for request validation.
from pydantic import BaseModel, Field

# Identify the current site in API responses; use "local" outside Kubernetes.
SITE_NAME = os.getenv("SITE_NAME", "local")
# Set the database connection string, with a local development default.
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://app:app@localhost:5432/app")

# The pool is initialized during FastAPI startup before request handlers use it.
pool: ConnectionPool


# Return whether PostgreSQL is in recovery mode (and therefore a replica).
def is_replica(conn) -> bool:
    # Query PostgreSQL's built-in role indicator and read its boolean result.
    return conn.execute("SELECT pg_is_in_recovery() AS r").fetchone()["r"]


# Ensure the items table exists when connected to a writable primary database.
def ensure_schema() -> None:
    # Acquire a pooled connection with a short timeout.
    with pool.connection(timeout=2) as conn:
        # A standby is read-only, so schema creation must wait for promotion.
        if is_replica(conn):
            return
        # Create the application table if this is its first startup.
        conn.execute(
            # Start the table definition.
            "CREATE TABLE IF NOT EXISTS items ("
            # Define the database-generated primary key.
            " id SERIAL PRIMARY KEY,"
            # Require a non-null item name.
            " name TEXT NOT NULL,"
            # Record which site accepted the write.
            " site TEXT NOT NULL,"
            # Store the creation timestamp, defaulting to the database time.
            " created_at TIMESTAMPTZ NOT NULL DEFAULT now())"
        )


# Manage resources for the lifetime of the FastAPI application.
@asynccontextmanager
# FastAPI invokes this async context manager during startup and shutdown.
async def lifespan(_: FastAPI):
    # Assign the pool at module scope so request handlers can use it.
    global pool
    # Configure a small pool and defer opening connections until needed.
    pool = ConnectionPool(DATABASE_URL, min_size=1, max_size=5, open=False, kwargs={"row_factory": dict_row})
    # Start opening the pool without blocking application startup.
    pool.open(wait=False)
    try:
        # Create the application table immediately if the primary is reachable.
        ensure_schema()
    # Allow startup if the database is temporarily unavailable or still starting.
    except (psycopg.Error, TimeoutError):
        pass
    # Hand control back to FastAPI to serve requests.
    yield
    # Close pooled connections cleanly when the application shuts down.
    pool.close()


# Create the API application and register the lifecycle manager.
app = FastAPI(title="hybrid-app", version="0.1.0", lifespan=lifespan)


# Define and validate the JSON body accepted by the create-item endpoint.
class ItemIn(BaseModel):
    # Require a non-empty item name with a maximum length of 200 characters.
    name: str = Field(min_length=1, max_length=200)


# Provide a lightweight liveness endpoint that does not require the database.
@app.get("/healthz")
# Return a simple healthy response and the configured site name.
def healthz():
    return {"status": "ok", "site": SITE_NAME}


# Provide a readiness endpoint that checks whether the database is reachable.
@app.get("/readyz")
# Report database role, or return HTTP 503 when it cannot be reached.
def readyz():
    try:
        # Acquire a pooled connection and determine whether it is primary or replica.
        with pool.connection(timeout=2) as conn:
            role = "replica" if is_replica(conn) else "primary"
    # Convert database connectivity failures into an HTTP Service Unavailable response.
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc
    # Return readiness state, site identity, and current database role.
    return {"status": "ready", "site": SITE_NAME, "db_role": role}


# Expose a root endpoint with service identity and database role.
@app.get("/")
# Return basic service information even if the database cannot be reached.
def root():
    # Initialize the response with stable service and site metadata.
    info = {"service": "hybrid-app", "site": SITE_NAME}
    try:
        # Query the database to determine the role shown to the caller.
        with pool.connection(timeout=2) as conn:
            info["db_role"] = "replica" if is_replica(conn) else "primary"
    # Keep this informational endpoint available when the database is down.
    except (psycopg.Error, TimeoutError):
        info["db_role"] = "unavailable"
    # Return the service metadata and best-effort database status.
    return info


# Expose a read endpoint with an optional case-insensitive name filter.
@app.get("/api/items")
# Return items matching the optional query string.
def list_items(q: str | None = None):
    # Begin with a query that selects the public item fields.
    sql = "SELECT id, name, site, created_at FROM items"
    # Start with no SQL parameters unless a filter is provided.
    params: tuple = ()
    # Add a parameterized substring search when q is non-empty.
    if q:
        sql += " WHERE name ILIKE %s"
        params = (f"%{q}%",)
    # Return results in stable identifier order.
    sql += " ORDER BY id"
    try:
        # Execute the query using a pooled connection and bound parameters.
        with pool.connection(timeout=2) as conn:
            return {"site": SITE_NAME, "items": conn.execute(sql, params).fetchall()}
    # Treat a missing table during initial setup as an empty collection.
    except psycopg.errors.UndefinedTable:
        return {"site": SITE_NAME, "items": []}
    # Surface other database failures as HTTP 503 responses.
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc


# Expose a write endpoint and return HTTP 201 when an item is created.
@app.post("/api/items", status_code=201)
# Validate the request body, ensure the table exists, and insert the item.
def create_item(item: ItemIn):
    try:
        # Create the table on demand when the app first connects to a primary.
        ensure_schema()
        # Acquire a connection for the insert operation.
        with pool.connection(timeout=2) as conn:
            # Insert the item with bound values and return the created row.
            row = conn.execute(
                "INSERT INTO items (name, site) VALUES (%s, %s) RETURNING id, name, site, created_at",
                (item.name, SITE_NAME),
            ).fetchone()
    # Explain that a replica cannot accept writes until it has been promoted.
    except psycopg.errors.ReadOnlySqlTransaction as exc:
        raise HTTPException(status_code=503, detail="site is a read-only replica") from exc
    # Convert other database connectivity or query failures into HTTP 503 responses.
    except (psycopg.Error, TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc
    # Return the inserted row to the API caller.
    return row
