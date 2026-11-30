import os
from datetime import timedelta

import pendulum
from airflow.sdk import dag, get_current_context, task

from pipeline.camada_dw import PASSOS_DIMENSAO
from pipeline.fontes import FONTES

PASTA_RELATORIOS = os.environ.get("COMPRAS_RELATORIOS", "/opt/airflow/relatorios")


@dag(
    dag_id="dw_compras_incremental",
    description="AdventureWorks Purchasing -> ODS -> DW (estrela) com auditoria de qualidade",
    schedule="40 6 * * 1-6",
    start_date=pendulum.datetime(2026, 11, 2, tz="America/Sao_Paulo"),
    catchup=False,
    max_active_runs=1,
    dagrun_timeout=timedelta(hours=1),
    default_args={"owner": "dw_compras", "retries": 1, "retry_delay": timedelta(minutes=1),
                  "execution_timeout": timedelta(minutes=20)},
    tags=["adventureworks", "compras", "ods", "star-schema"],
    doc_md=__doc__,
)
def dw_compras_incremental():

    @task
    def conferir_ambiente() -> list[str]:
        from pipeline import conexoes
        with conexoes.postgres() as pg:
            faltando = pg.execute("""
                SELECT s FROM unnest(ARRAY['controle','ods','dw','qualidade','bi']) s
                WHERE NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = s)""").fetchall()
        if faltando:
            raise RuntimeError("Estrutura ausente no PostgreSQL "
                               f"{[s for (s,) in faltando]}: execute a DAG dw_compras_implantacao.")
        return [f.nome for f in FONTES]

    @task(pool="leitura_origem", map_index_template="{{ fonte_atual }}")
    def capturar(fonte: str) -> dict:
        from pipeline.captura import capturar as capturar_fonte
        contexto = get_current_context()
        contexto["fonte_atual"] = fonte
        return capturar_fonte(fonte, contexto["run_id"])

    @task
    def abrir_lote() -> int:
        from pipeline.camada_dw import abrir_lote as abrir
        lote = abrir(get_current_context()["run_id"])
        print(f"Lote {lote['lote_id']}: janela ({lote['corte_inicio']}, {lote['corte_fim']}]")
        return lote["lote_id"]

    @task(map_index_template="{{ passo_atual }}")
    def montar_dimensao(lote_id: int, passo: str) -> dict:
        from pipeline.camada_dw import executar_passo
        get_current_context()["passo_atual"] = passo
        return executar_passo(passo)

    @task
    def montar_fato(lote_id: int) -> dict:
        from pipeline.camada_dw import executar_passo
        return executar_passo("fato_compra")

    @task(retries=0)
    def auditar_qualidade(lote_id: int) -> dict:
        from pipeline.qualidade import auditar
        return auditar(lote_id)

    @task
    def publicar_lote(lote_id: int) -> dict:
        from pipeline.camada_dw import publicar_lote as publicar
        return publicar(lote_id)

    @task
    def gerar_relatorio(lote_id: int) -> dict:
        from pipeline.relatorio import gerar
        return gerar(lote_id, PASTA_RELATORIOS)

    capturas = capturar.expand(fonte=conferir_ambiente())
    lote = abrir_lote()
    capturas >> lote

    dimensoes = montar_dimensao.partial(lote_id=lote).expand(passo=list(PASSOS_DIMENSAO))
    fato = montar_fato(lote)
    dimensoes >> fato

    auditoria = auditar_qualidade(lote)
    publicacao = publicar_lote(lote)
    fato >> auditoria >> publicacao >> gerar_relatorio(lote)


dw_compras_incremental()
