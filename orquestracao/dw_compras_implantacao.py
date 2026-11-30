import pendulum
from airflow.sdk import dag, task


@dag(
    dag_id="dw_compras_implantacao",
    description="Restaura a origem e cria a estrutura do DW de Compras",
    schedule=None,
    start_date=pendulum.datetime(2026, 11, 2, tz="America/Sao_Paulo"),
    catchup=False,
    tags=["adventureworks", "compras", "implantacao"],
    doc_md=__doc__,
)
def dw_compras_implantacao():

    @task
    def restaurar_origem() -> dict:
        from pipeline.implantacao import restaurar_origem as restaurar
        return restaurar()

    @task
    def conferir_origem() -> dict:
        from pipeline.implantacao import conferir_origem as conferir
        return conferir()

    @task
    def criar_estrutura() -> list[str]:
        from pipeline.camada_dw import criar_estrutura as criar
        return criar()

    restaurar_origem() >> conferir_origem() >> criar_estrutura()


dw_compras_implantacao()
