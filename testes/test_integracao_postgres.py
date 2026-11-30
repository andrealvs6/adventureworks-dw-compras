from datetime import datetime, timedelta
from decimal import Decimal
import os
from pathlib import Path
import time

import pytest

DSN = os.environ.get("COMPRAS_PG_DSN")
CSV = os.environ.get("AW_CSV_DIR")
pytestmark = pytest.mark.skipif(not (DSN and CSV), reason="defina COMPRAS_PG_DSN e AW_CSV_DIR")


@pytest.fixture(scope="module")
def ambiente():
    import psycopg
    from pipeline import camada_dw
    from testes import dados_csv
    with psycopg.connect(DSN, autocommit=True) as pg:
        pg.execute("DROP SCHEMA IF EXISTS bi, qualidade, dw, ods, controle CASCADE")
    camada_dw.criar_estrutura()
    origem = {nome: dados_csv.linhas(Path(CSV), nome) for nome in dados_csv.LAYOUT}
    return {"origem": origem}


def executar(origem, execucao):
    import psycopg
    from pipeline import camada_dw, captura, qualidade
    from pipeline.fontes import FONTES
    from testes.dados_csv import chaves
    capturas = {}
    with psycopg.connect(DSN, autocommit=True) as pg:
        for fonte in FONTES:
            marca = captura.ler_marca(pg, fonte)
            desde = marca - captura.MARGEM if marca else None
            linhas = [l for l in origem[fonte.nome] if desde is None or l[-1] >= desde]
            capturas[fonte.nome] = captura.gravar_no_ods(
                pg, fonte, linhas, chaves(origem[fonte.nome], fonte.nome), execucao, marca, time.monotonic())
    lote = camada_dw.abrir_lote(execucao)["lote_id"]
    passos = {p: camada_dw.executar_passo(p)["linhas"]
              for p in (*camada_dw.PASSOS_DIMENSAO, *camada_dw.PASSOS_FATO)}
    auditoria = qualidade.auditar(lote)
    camada_dw.publicar_lote(lote)
    return {"lote": lote, "capturas": capturas, "passos": passos, "auditoria": auditoria}


def consulta(sql, parametros=()):
    import psycopg
    with psycopg.connect(DSN) as pg:
        return pg.execute(sql, parametros).fetchall()


def test_1_carga_completa(ambiente):
    r = executar(ambiente["origem"], "teste_1_completa")
    ambiente["r1"] = r
    origem = ambiente["origem"]
    assert r["capturas"]["pedido_item"]["inseridas"] == len(origem["pedido_item"])
    assert consulta("SELECT count(*) FROM dw.fato_compra")[0][0] == len(origem["pedido_item"])
    assert consulta("SELECT count(DISTINCT pedido_id) FROM dw.fato_compra")[0][0] == len(origem["pedido_cabecalho"])
    frete = sum(l[10] for l in origem["pedido_cabecalho"]); imposto = sum(l[9] for l in origem["pedido_cabecalho"])
    assert consulta("SELECT sum(frete_rateado), sum(imposto_rateado) FROM dw.fato_compra")[0] == (frete, imposto)
    assert "Q08" in r["auditoria"]["alertas"]
    assert all(x["aprovada"] for x in r["auditoria"]["resultados"])
    for i in range(1, 11):
        view = consulta("SELECT table_name FROM information_schema.views "
                        "WHERE table_schema = 'bi' AND table_name LIKE %s", (f"i{i:02d}%",))
        assert view, f"indicador i{i:02d} ausente"
        assert consulta(f"SELECT count(*) FROM bi.{view[0][0]}")[0][0] > 0


def test_2_incremental_com_mudancas(ambiente):
    origem = ambiente["origem"]
    agora = datetime.now().replace(microsecond=0)
    origem["fornecedor"] = [(*l[:2], "Australia Bike Retailer Ltda", 3, *l[4:6], agora) if l[0] == 1492 else l
                            for l in origem["fornecedor"]]
    origem["pedido_cabecalho"] = [(*l[:10], l[10] + 10, agora) if l[0] == 1 else l
                                  for l in origem["pedido_cabecalho"]]
    removido = next(l for l in origem["pedido_item"] if l[0] == 3)
    origem["pedido_item"] = [l for l in origem["pedido_item"] if l[:2] != removido[:2]]
    origem["pedido_cabecalho"] = [(*l[:8], l[8] - removido[3] * removido[5], *l[9:11], agora)
                                  if l[0] == 3 else l for l in origem["pedido_cabecalho"]]
    origem["pedido_cabecalho"].append((99001, 0, 2, 258, 1492, 3, agora, agora + timedelta(days=5),
                                       Decimal("500.0000"), Decimal("40.0000"), Decimal("12.5000"), agora))
    origem["pedido_item"].append((99001, 99001, agora + timedelta(days=10), 10, 1, Decimal("50.0000"),
                                  Decimal("0.00"), Decimal("0.00"), agora))

    r = executar(origem, "teste_2_incremental")
    c = r["capturas"]
    assert c["fornecedor"]["alteradas"] == 1
    assert (c["pedido_cabecalho"]["inseridas"], c["pedido_cabecalho"]["alteradas"]) == (1, 2)
    assert (c["pedido_item"]["inseridas"], c["pedido_item"]["excluidas"]) == (1, 1)

    versoes = consulta("""SELECT nome, classificacao_credito, versao_atual FROM dw.dim_fornecedor
                          WHERE fornecedor_id = 1492 ORDER BY fornecedor_sk""")
    assert [v[1:] for v in versoes] == [(1, False), (3, True)]
    assert {v[0] for v in versoes} == {"Australia Bike Retailer Ltda"}
    pedidos = dict(consulta("""SELECT DISTINCT f.pedido_id, d.versao_atual FROM dw.fato_compra f
                               JOIN dw.dim_fornecedor d USING (fornecedor_sk) WHERE d.fornecedor_id = 1492"""))
    assert pedidos.pop(99001) is True and pedidos and not any(pedidos.values())
    assert consulta("SELECT count(*) FROM dw.fato_compra WHERE pedido_id = 3 AND linha_id = %s",
                    (removido[1],))[0][0] == 0
    assert consulta("SELECT sum(frete_rateado) FROM dw.fato_compra WHERE pedido_id = 1")[0][0] == \
        next(l[10] for l in origem["pedido_cabecalho"] if l[0] == 1)
    assert all(x["aprovada"] for x in r["auditoria"]["resultados"])


def test_3_incremental_sem_mudancas(ambiente):
    r = executar(ambiente["origem"], "teste_3_sem_mudancas")
    assert all(c["inseridas"] == c["alteradas"] == c["excluidas"] == 0 for c in r["capturas"].values())
    assert sum(r["passos"].values()) == 0


def test_4_relatorio(ambiente, tmp_path):
    from pipeline import relatorio
    lote = consulta("SELECT max(lote_id) FROM controle.lote WHERE situacao = 'publicado'")[0][0]
    saida = relatorio.gerar(lote, str(tmp_path))
    pasta = Path(saida["pasta"])
    assert (pasta / "RELATORIO.md").stat().st_size > 1000
    assert len(list(pasta.glob("i*.csv"))) == 10


def test_5_lote_reprovado_nao_publica_e_e_reprocessado(ambiente):
    from pipeline.qualidade import LoteReprovado
    origem = ambiente["origem"]
    agora = datetime.now().replace(microsecond=0) + timedelta(seconds=1)
    original = next(l for l in origem["pedido_item"] if l[0] == 1)
    ruim = (*original[:6], Decimal("1.00"), Decimal("5.00"), agora)
    origem["pedido_item"] = [ruim if l[:2] == original[:2] else l for l in origem["pedido_item"]]
    with pytest.raises(LoteReprovado, match="Q06"):
        executar(origem, "teste_5_reprovado")
    lote_reprovado, situacao = consulta("SELECT lote_id, situacao FROM controle.lote ORDER BY lote_id DESC LIMIT 1")[0]
    assert situacao == "aberto"

    corrigido = (*original[:8], agora + timedelta(seconds=1))
    origem["pedido_item"] = [corrigido if l[:2] == original[:2] else l for l in origem["pedido_item"]]
    r = executar(origem, "teste_5_corrigido")
    assert consulta("SELECT situacao FROM controle.lote WHERE lote_id = %s", (lote_reprovado,))[0][0] == "descartado"
    inicio_novo, = consulta("SELECT corte_inicio FROM controle.lote WHERE lote_id = %s", (r["lote"],))[0]
    fim_publicado, = consulta("""SELECT max(corte_fim) FROM controle.lote
                                 WHERE situacao = 'publicado' AND lote_id < %s""", (r["lote"],))[0]
    assert inicio_novo == fim_publicado
    assert consulta("SELECT qtd_recebida, qtd_rejeitada FROM dw.fato_compra WHERE pedido_id = 1 AND linha_id = %s",
                    (original[1],))[0] == (original[6], original[7])
