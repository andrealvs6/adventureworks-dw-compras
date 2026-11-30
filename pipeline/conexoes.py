import os

import psycopg

ORIGEM = "origem_mssql"
DESTINO = "dw_postgres"


def _connection(conn_id):
    from airflow.sdk import Connection
    return Connection.get(conn_id)


def postgres() -> psycopg.Connection:
    dsn = os.environ.get("COMPRAS_PG_DSN")
    if dsn:
        return psycopg.connect(dsn)
    c = _connection(DESTINO)
    return psycopg.connect(host=c.host, port=c.port or 5432, dbname=c.schema, user=c.login,
                           password=c.password, connect_timeout=10,
                           application_name="dw_compras")


def sqlserver(banco: str | None = None):
    import pymssql
    c = _connection(ORIGEM)
    return pymssql.connect(server=c.host, port=c.port or 1433, user=c.login, password=c.password,
                           database=banco or c.schema, login_timeout=10, timeout=300,
                           charset="UTF-8", appname="dw_compras")
