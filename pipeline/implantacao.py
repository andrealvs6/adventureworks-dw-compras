import re

from pipeline import conexoes
from pipeline.fontes import COLUNA_MARCA, FONTES

ARQUIVO_BACKUP = "/var/opt/mssql/backup/AdventureWorks2022.bak"


def restaurar_origem() -> dict:
    destino = conexoes._connection(conexoes.ORIGEM).schema
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,100}", destino or ""):
        raise ValueError("Nome de banco invalido na Connection origem_mssql (campo schema).")
    conn = conexoes.sqlserver("master")
    conn.autocommit(True)
    try:
        cur = conn.cursor(as_dict=True)
        cur.execute("SELECT name FROM sys.databases WHERE name = %s", (destino,))
        if cur.fetchone():
            return {"banco": destino, "restaurado": False, "motivo": "ja existe"}
        cur.execute("RESTORE FILELISTONLY FROM DISK = %s", (ARQUIVO_BACKUP,))
        arquivos = cur.fetchall()
        movimentos, parametros = [], [ARQUIVO_BACKUP]
        for arquivo in arquivos:
            extensao = "mdf" if arquivo["Type"] == "D" else "ldf"
            movimentos.append("MOVE %s TO %s")
            parametros += [arquivo["LogicalName"],
                           f"/var/opt/mssql/data/{destino}_{arquivo['FileId']}.{extensao}"]
        cur.execute(f"RESTORE DATABASE [{destino}] FROM DISK = %s WITH {', '.join(movimentos)}, RECOVERY",
                    tuple(parametros))
        while cur.nextset():
            pass
    finally:
        conn.close()
    return {"banco": destino, "restaurado": True, "arquivos": len(arquivos)}


def conferir_origem() -> dict:
    conn = conexoes.sqlserver()
    faltando = []
    try:
        cur = conn.cursor()
        for fonte in FONTES:
            esquema, tabela = fonte.tabela.split(".")
            cur.execute("""SELECT count(*) FROM INFORMATION_SCHEMA.COLUMNS
                           WHERE TABLE_SCHEMA = %s AND TABLE_NAME = %s AND COLUMN_NAME IN %s""",
                        (esquema, tabela, tuple(fonte.colunas_origem)))
            if cur.fetchone()[0] != len(fonte.colunas_origem):
                faltando.append(fonte.tabela)
    finally:
        conn.close()
    if faltando:
        raise RuntimeError(f"Tabelas ou colunas ausentes na origem ({COLUNA_MARCA} incluida): {faltando}")
    return {"tabelas_conferidas": len(FONTES)}
