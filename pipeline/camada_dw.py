from pathlib import Path
import time

from pipeline import conexoes

PASTA_BANCO = Path(__file__).resolve().parent.parent / "banco"
PASSOS_DIMENSAO = ("dim_calendario", "dim_fornecedor", "dim_funcionario", "dim_transportadora",
                   "dim_produto")
PASSOS_FATO = ("fato_compra",)
SCRIPTS_ESTRUTURA = ("01_controle.sql", "02_ods.sql", "03_dw.sql", "04_qualidade.sql",
                     "05_indicadores.sql")


def criar_estrutura() -> list[str]:
    with conexoes.postgres() as pg:
        for script in SCRIPTS_ESTRUTURA:
            pg.execute((PASTA_BANCO / script).read_text(encoding="utf-8"))
    return list(SCRIPTS_ESTRUTURA)


def abrir_lote(execucao: str) -> dict:
    with conexoes.postgres() as pg:
        lote_id = pg.execute("SELECT controle.abrir_lote(%s)", (execucao,)).fetchone()[0]
        inicio, fim = pg.execute("SELECT corte_inicio::text, corte_fim::text FROM controle.lote WHERE lote_id = %s",
                                 (lote_id,)).fetchone()
    return {"lote_id": lote_id, "corte_inicio": str(inicio), "corte_fim": str(fim)}


def executar_passo(passo: str) -> dict:
    if passo not in (*PASSOS_DIMENSAO, *PASSOS_FATO):
        raise ValueError(f"Passo desconhecido: {passo}")
    script = (PASTA_BANCO / "passos" / f"{passo}.sql").read_text(encoding="utf-8")
    inicio = time.monotonic()
    with conexoes.postgres() as pg:
        lote_id = pg.execute("SELECT lote_id FROM controle.janela()").fetchone()[0]
        pg.execute("SELECT pg_advisory_xact_lock(hashtext(%s))", ("dw:" + passo,))
        cur = pg.execute(script)
        linhas = 0
        while True:
            if cur.description:
                linhas = cur.fetchone()[0]
            if not cur.nextset():
                break
        duracao = round(time.monotonic() - inicio, 2)
        pg.execute("""INSERT INTO controle.passo (lote_id, passo, linhas, duracao_seg)
                      VALUES (%s, %s, %s, %s)
                      ON CONFLICT (lote_id, passo) DO UPDATE
                         SET linhas = EXCLUDED.linhas, duracao_seg = EXCLUDED.duracao_seg,
                             executado_em = now()""", (lote_id, passo, linhas, duracao))
    return {"lote_id": lote_id, "passo": passo, "linhas": linhas, "duracao_seg": duracao}


def publicar_lote(lote_id: int) -> dict:
    with conexoes.postgres() as pg:
        pg.execute("SELECT controle.publicar_lote(%s)", (lote_id,))
        resumo = pg.execute("""SELECT count(*), COALESCE(sum(linhas), 0)
                               FROM controle.passo WHERE lote_id = %s""", (lote_id,)).fetchone()
    return {"lote_id": lote_id, "passos": resumo[0], "linhas_gravadas": resumo[1]}
