from datetime import datetime, timedelta
import time

from psycopg import sql

from pipeline import conexoes
from pipeline.fontes import COLUNA_MARCA, Fonte, POR_NOME

MARGEM = timedelta(minutes=30)


class CapturaInvalida(RuntimeError):
    pass


def consulta_origem(fonte: Fonte, desde: datetime | None) -> tuple[str, tuple]:
    condicoes, parametros = [], ()
    if fonte.filtro:
        condicoes.append(f"({fonte.filtro})")
    if desde is not None:
        condicoes.append(f"{COLUNA_MARCA} >= %s")
        parametros = (desde,)
    onde = f" WHERE {' AND '.join(condicoes)}" if condicoes else ""
    return f"SELECT {', '.join(fonte.colunas_origem)} FROM {fonte.tabela}{onde}", parametros


def consulta_chaves(fonte: Fonte) -> str:
    onde = f" WHERE {fonte.filtro}" if fonte.filtro else ""
    return f"SELECT {', '.join(fonte.chave)} FROM {fonte.tabela}{onde}"


def ler_origem(fonte: Fonte, desde: datetime | None) -> tuple[list, list]:
    conn = conexoes.sqlserver()
    try:
        cur = conn.cursor()
        cur.execute(*consulta_origem(fonte, desde))
        linhas = cur.fetchall()
        cur.execute(consulta_chaves(fonte))
        chaves = cur.fetchall()
    finally:
        conn.close()
    return linhas, chaves


def ler_marca(pg, fonte: Fonte) -> datetime | None:
    linha = pg.execute("SELECT valor FROM controle.marca_dagua WHERE fonte = %s", (fonte.nome,)).fetchone()
    return linha[0] if linha else None


def gravar_no_ods(pg, fonte: Fonte, linhas: list, chaves: list, execucao: str,
                  marca_inicial: datetime | None, inicio: float) -> dict:
    tabela = sql.Identifier("ods", fonte.nome)
    colunas = sql.SQL(", ").join(map(sql.Identifier, fonte.colunas_ods))
    chave = sql.SQL(", ").join(map(sql.Identifier, fonte.chave_ods))
    dados = [c for c in fonte.colunas_ods if c not in fonte.chave_ods]
    posicao_marca = len(fonte.colunas_ods) - 1

    if not chaves and pg.execute(sql.SQL("SELECT EXISTS (SELECT 1 FROM {} WHERE NOT _excluido)")
                                 .format(tabela)).fetchone()[0]:
        raise CapturaInvalida(f"A origem devolveu zero chaves para {fonte.tabela}, mas o ODS tem "
                              "dados. Captura interrompida para nao excluir tudo por engano.")

    with pg.transaction():
        pg.execute("SELECT pg_advisory_xact_lock(hashtext(%s))", ("ods:" + fonte.nome,))

        pg.execute(sql.SQL("CREATE TEMP TABLE chegada (LIKE {} INCLUDING DEFAULTS) ON COMMIT DROP")
                   .format(tabela))
        with pg.cursor().copy(sql.SQL("COPY chegada ({}) FROM STDIN").format(colunas)) as copia:
            for linha in linhas:
                copia.write_row(linha)

        resultado = pg.execute(sql.SQL("""
            INSERT INTO {tabela} AS o ({colunas}, _capturado_em, _excluido)
            SELECT {colunas}, now(), false FROM chegada
            ON CONFLICT ({chave}) DO UPDATE
               SET {atribuicoes}, _capturado_em = now(), _excluido = false
             WHERE o._excluido OR ({antigos}) IS DISTINCT FROM ({novos})
            RETURNING (xmax = 0) AS inserida""").format(
                tabela=tabela, colunas=colunas, chave=chave,
                atribuicoes=sql.SQL(", ").join(
                    sql.SQL("{c} = EXCLUDED.{c}").format(c=sql.Identifier(c)) for c in fonte.colunas_ods),
                antigos=sql.SQL(", ").join(sql.SQL("o.{}").format(sql.Identifier(c)) for c in dados),
                novos=sql.SQL(", ").join(sql.SQL("EXCLUDED.{}").format(sql.Identifier(c)) for c in dados),
            )).fetchall()
        inseridas = sum(1 for (nova,) in resultado if nova)
        alteradas = len(resultado) - inseridas

        pg.execute(sql.SQL("CREATE TEMP TABLE chaves_origem AS SELECT {chave} FROM {tabela} LIMIT 0")
                   .format(chave=chave, tabela=tabela))
        with pg.cursor().copy(sql.SQL("COPY chaves_origem ({}) FROM STDIN").format(chave)) as copia:
            for linha in chaves:
                copia.write_row(linha)
        excluidas = pg.execute(sql.SQL("""
            UPDATE {tabela} o SET _excluido = true, _capturado_em = now()
            WHERE NOT o._excluido
              AND NOT EXISTS (SELECT 1 FROM chaves_origem k WHERE ({k}) = ({o}))""").format(
                tabela=tabela,
                k=sql.SQL(", ").join(sql.SQL("k.{}").format(sql.Identifier(c)) for c in fonte.chave_ods),
                o=sql.SQL(", ").join(sql.SQL("o.{}").format(sql.Identifier(c)) for c in fonte.chave_ods),
            )).rowcount
        pg.execute("DROP TABLE chaves_origem")

        marcas = [linha[posicao_marca] for linha in linhas if linha[posicao_marca] is not None]
        marca_final = max([*marcas, *([marca_inicial] if marca_inicial else [])], default=None)
        if marca_final is not None:
            pg.execute("""INSERT INTO controle.marca_dagua (fonte, valor) VALUES (%s, %s)
                          ON CONFLICT (fonte) DO UPDATE SET valor = EXCLUDED.valor, atualizada_em = now()""",
                       (fonte.nome, marca_final))
        registro = {"execucao": execucao, "fonte": fonte.nome, "marca_inicial": marca_inicial,
                    "marca_final": marca_final, "linhas_lidas": len(linhas), "inseridas": inseridas,
                    "alteradas": alteradas, "excluidas": excluidas,
                    "duracao_seg": round(time.monotonic() - inicio, 2)}
        pg.execute("""INSERT INTO controle.captura (execucao, fonte, marca_inicial, marca_final,
                          linhas_lidas, inseridas, alteradas, excluidas, duracao_seg)
                      VALUES (%(execucao)s, %(fonte)s, %(marca_inicial)s, %(marca_final)s,
                          %(linhas_lidas)s, %(inseridas)s, %(alteradas)s, %(excluidas)s,
                          %(duracao_seg)s)""", registro)
    return registro


def capturar(nome_fonte: str, execucao: str) -> dict:
    fonte = POR_NOME[nome_fonte]
    inicio = time.monotonic()
    with conexoes.postgres() as pg:
        pg.autocommit = True
        marca = ler_marca(pg, fonte)
        linhas, chaves = ler_origem(fonte, marca - MARGEM if marca else None)
        registro = gravar_no_ods(pg, fonte, linhas, chaves, execucao, marca, inicio)
    registro["modo"] = "completa" if marca is None else "incremental"
    return {k: (v.isoformat() if isinstance(v, datetime) else v) for k, v in registro.items()}
