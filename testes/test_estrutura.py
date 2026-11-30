from pathlib import Path
import re

from pipeline import captura, camada_dw
from pipeline.fontes import FONTES
from pipeline.relatorio import INDICADORES

BANCO = Path(__file__).resolve().parents[1] / "banco"


def _colunas_ods():
    texto = (BANCO / "02_ods.sql").read_text(encoding="utf-8")
    tabelas = {}
    for nome, corpo in re.findall(r"CREATE TABLE IF NOT EXISTS ods\.(\w+) \((.*?)\n\);", texto, re.S):
        tabelas[nome] = [linha.split()[0] for linha in corpo.strip().splitlines()
                         if linha.strip() and not linha.strip().startswith(("PRIMARY", "--"))]
    return tabelas


def test_ods_tem_exatamente_as_colunas_capturadas():
    ods = _colunas_ods()
    assert set(ods) == {f.nome for f in FONTES}
    for fonte in FONTES:
        assert ods[fonte.nome] == [*fonte.colunas_ods, "_capturado_em", "_excluido"], fonte.nome


def test_consultas_de_origem():
    fonte = next(f for f in FONTES if f.nome == "pessoa")
    completa, parametros = captura.consulta_origem(fonte, None)
    assert parametros == () and "ModifiedDate >=" not in completa and "HumanResources.Employee" in completa
    incremental, parametros = captura.consulta_origem(fonte, "2026-01-01")
    assert incremental.endswith("AND ModifiedDate >= %s") and parametros == ("2026-01-01",)
    assert captura.consulta_chaves(fonte).startswith("SELECT BusinessEntityID FROM Person.Person WHERE")


def test_todo_passo_tem_script_e_janela():
    for passo in (*camada_dw.PASSOS_DIMENSAO, *camada_dw.PASSOS_FATO):
        script = (BANCO / "passos" / f"{passo}.sql").read_text(encoding="utf-8")
        assert "controle.janela()" in script or passo == "dim_calendario", passo
        assert script.rstrip().endswith(";") and "AS linhas" in script, passo


def test_dez_indicadores_e_dez_regras():
    views = re.findall(r"CREATE OR REPLACE VIEW bi\.(\w+)", (BANCO / "05_indicadores.sql").read_text(encoding="utf-8"))
    assert views == [v for v, *_ in INDICADORES] and len(views) == 10
    regras = re.findall(r"^\('(Q\d\d)'", (BANCO / "04_qualidade.sql").read_text(encoding="utf-8"), re.M)
    assert regras == [f"Q{i:02d}" for i in range(1, 11)]


def test_scripts_de_estrutura_existem():
    for script in camada_dw.SCRIPTS_ESTRUTURA:
        assert (BANCO / script).is_file()
