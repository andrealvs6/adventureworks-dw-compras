from pathlib import Path

import pytest

pytest.importorskip("airflow")
PASTA = Path(__file__).resolve().parents[1] / "orquestracao"


@pytest.fixture(scope="module")
def dags():
    from airflow.dag_processing.dagbag import DagBag
    bag = DagBag(dag_folder=str(PASTA))
    assert not bag.import_errors, bag.import_errors
    return bag.dags


def test_dag_incremental(dags):
    dag = dags["dw_compras_incremental"]
    anteriores = {t.task_id: t.upstream_task_ids for t in dag.tasks}
    assert anteriores["capturar"] == {"conferir_ambiente"}
    assert "capturar" in anteriores["abrir_lote"]
    assert "montar_dimensao" in anteriores["montar_fato"]
    assert "montar_fato" in anteriores["auditar_qualidade"]
    assert "auditar_qualidade" in anteriores["publicar_lote"]
    assert "publicar_lote" in anteriores["gerar_relatorio"]
    assert dag.get_task("capturar").pool == "leitura_origem"


def test_dag_implantacao(dags):
    dag = dags["dw_compras_implantacao"]
    assert [t.task_id for t in dag.topological_sort()] == ["restaurar_origem", "conferir_origem", "criar_estrutura"]
