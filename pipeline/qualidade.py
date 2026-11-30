from pipeline import conexoes


class LoteReprovado(RuntimeError):
    pass


def auditar(lote_id: int) -> dict:
    resultados = []
    with conexoes.postgres() as pg:
        regras = pg.execute("""SELECT codigo, descricao, severidade, consulta
                               FROM qualidade.regra WHERE ativa ORDER BY codigo""").fetchall()
        for codigo, descricao, severidade, consulta in regras:
            violacoes = pg.execute(consulta).fetchone()[0]
            aprovada = violacoes == 0 or severidade == "alerta"
            pg.execute("""INSERT INTO qualidade.resultado (lote_id, codigo, violacoes, aprovada)
                          VALUES (%s, %s, %s, %s)
                          ON CONFLICT (lote_id, codigo) DO UPDATE
                             SET violacoes = EXCLUDED.violacoes, aprovada = EXCLUDED.aprovada,
                                 verificada_em = now()""", (lote_id, codigo, violacoes, aprovada))
            resultados.append({"codigo": codigo, "descricao": descricao, "severidade": severidade,
                               "violacoes": violacoes, "aprovada": aprovada})
        pg.commit()

    reprovadas = [r for r in resultados if not r["aprovada"]]
    if reprovadas:
        detalhe = "; ".join(f"{r['codigo']} ({r['violacoes']}): {r['descricao']}" for r in reprovadas)
        raise LoteReprovado(f"Lote {lote_id} reprovado na qualidade -> {detalhe}")
    alertas = [r["codigo"] for r in resultados if r["severidade"] == "alerta" and r["violacoes"]]
    return {"lote_id": lote_id, "regras": len(resultados), "alertas": alertas, "resultados": resultados}
