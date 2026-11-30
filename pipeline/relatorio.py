import csv
from decimal import Decimal
from pathlib import Path

from pipeline import conexoes

INDICADORES = (
    ("i01_gasto_anual", "Gasto anual com mercadoria", "ano"),
    ("i02_custo_total_aquisicao", "Custo total de aquisição (mercadoria + frete + imposto)", None),
    ("i03_ticket_pedido", "Ticket médio e mediano por pedido", "ano"),
    ("i04_curva_abc_fornecedores", "Curva ABC de fornecedores", "participacao_acumulada_pct"),
    ("i05_lead_time_transportadora", "Lead time de envio por transportadora", "dias_medio"),
    ("i06_taxa_recebimento", "Taxa de recebimento (pedidos concluídos)", "ano"),
    ("i07_rejeicao_por_categoria", "Rejeição no recebimento por categoria", "rejeicao_pct DESC"),
    ("i08_preco_vs_custo_padrao", "Preço pago x custo padrão", "categoria"),
    ("i09_gasto_mensal_media_movel", "Gasto mensal e média móvel de 3 meses", "ano_mes"),
    ("i10_carteira_por_situacao", "Carteira de pedidos por situação", "pedidos DESC"),
)
LINHAS_NO_RESUMO = 12


def _fmt(valor):
    if valor is None:
        return "-"
    if isinstance(valor, (Decimal, float)):
        return f"{valor:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return str(valor)


def _tabela_md(colunas, linhas):
    saida = ["| " + " | ".join(colunas) + " |", "|" + "---|" * len(colunas)]
    saida += ["| " + " | ".join(_fmt(v) for v in linha) + " |" for linha in linhas]
    return "\n".join(saida)


def _consulta(pg, sql_texto, parametros=()):
    cur = pg.execute(sql_texto, parametros)
    return [c.name for c in cur.description], cur.fetchall()


def gerar(lote_id: int, pasta_base: str) -> dict:
    pasta = Path(pasta_base) / f"lote_{lote_id:05d}"
    pasta.mkdir(parents=True, exist_ok=True)
    partes = [f"# Relatório do lote {lote_id} — DW de Compras AdventureWorks", ""]
    with conexoes.postgres() as pg:
        pg.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        execucao = pg.execute("SELECT execucao FROM controle.lote WHERE lote_id = %s", (lote_id,)).fetchone()
        partes += [f"Execução: `{execucao[0] if execucao else '-'}`", "", "## Captura (origem → ODS)", ""]
        partes.append(_tabela_md(*_consulta(pg, """
            SELECT fonte, marca_inicial IS NULL AS completa, linhas_lidas, inseridas, alteradas, excluidas
            FROM controle.captura WHERE execucao = (SELECT execucao FROM controle.lote WHERE lote_id = %s)
            ORDER BY fonte""", (lote_id,))))
        partes += ["", "## Passos do DW (ODS → DW)", ""]
        partes.append(_tabela_md(*_consulta(pg, """SELECT passo, linhas, duracao_seg FROM controle.passo
                                                    WHERE lote_id = %s ORDER BY executado_em""", (lote_id,))))
        partes += ["", "## Auditoria de qualidade", ""]
        partes.append(_tabela_md(*_consulta(pg, """
            SELECT r.codigo, g.severidade, r.violacoes, r.aprovada, g.descricao
            FROM qualidade.resultado r JOIN qualidade.regra g USING (codigo)
            WHERE r.lote_id = %s ORDER BY r.codigo""", (lote_id,))))
        partes += ["", "## Indicadores", ""]
        for view, titulo, ordem in INDICADORES:
            colunas, linhas = _consulta(pg, f"SELECT * FROM bi.{view}" + (f" ORDER BY {ordem}" if ordem else ""))
            with (pasta / f"{view}.csv").open("w", newline="", encoding="utf-8") as arquivo:
                escritor = csv.writer(arquivo, delimiter=";")
                escritor.writerow(colunas)
                escritor.writerows(linhas)
            partes += [f"### {view[:3].upper()} — {titulo}", ""]
            partes.append(_tabela_md(colunas, linhas[:LINHAS_NO_RESUMO]))
            if len(linhas) > LINHAS_NO_RESUMO:
                partes.append(f"\n_{len(linhas) - LINHAS_NO_RESUMO} linhas a mais em `{view}.csv`._")
            partes.append("")
    resumo = pasta / "RELATORIO.md"
    resumo.write_text("\n".join(partes), encoding="utf-8")
    return {"lote_id": lote_id, "pasta": str(pasta), "arquivos": len(INDICADORES) + 1}
