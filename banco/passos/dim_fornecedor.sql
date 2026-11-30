CREATE TEMP TABLE fornecedor_mudou ON COMMIT DROP AS
SELECT o.*,
       CASE o.creditrating WHEN 1 THEN 'Superior' WHEN 2 THEN 'Excelente'
                           WHEN 3 THEN 'Acima da média' WHEN 4 THEN 'Média'
                           WHEN 5 THEN 'Abaixo da média' ELSE 'Sem classificação' END AS faixa
FROM ods.fornecedor o, controle.janela() j
WHERE o._capturado_em > j.corte_inicio AND o._capturado_em <= j.corte_fim;

UPDATE dw.dim_fornecedor d
SET valido_ate = m._capturado_em, versao_atual = false, excluido_origem = true
FROM fornecedor_mudou m
WHERE m._excluido AND d.fornecedor_id = m.businessentityid AND d.versao_atual;

UPDATE dw.dim_fornecedor d
SET nome = m.name, numero_conta = m.accountnumber
FROM fornecedor_mudou m
WHERE NOT m._excluido AND d.fornecedor_id = m.businessentityid
  AND (d.nome, d.numero_conta) IS DISTINCT FROM (m.name, m.accountnumber);

UPDATE dw.dim_fornecedor d
SET valido_ate = m._capturado_em, versao_atual = false
FROM fornecedor_mudou m
WHERE NOT m._excluido AND d.fornecedor_id = m.businessentityid AND d.versao_atual
  AND (d.classificacao_credito, d.preferencial, d.cadastro_ativo)
      IS DISTINCT FROM (m.creditrating, m.preferredvendorstatus, m.activeflag);

WITH novas AS (
    INSERT INTO dw.dim_fornecedor (fornecedor_id, numero_conta, nome, classificacao_credito,
                                   faixa_credito, preferencial, cadastro_ativo, valido_de)
    SELECT m.businessentityid, m.accountnumber, m.name, m.creditrating, m.faixa,
           COALESCE(m.preferredvendorstatus, false), COALESCE(m.activeflag, false),
           CASE WHEN EXISTS (SELECT 1 FROM dw.dim_fornecedor h WHERE h.fornecedor_id = m.businessentityid)
                THEN m._capturado_em ELSE '-infinity' END
    FROM fornecedor_mudou m
    WHERE NOT m._excluido
      AND NOT EXISTS (SELECT 1 FROM dw.dim_fornecedor d
                      WHERE d.fornecedor_id = m.businessentityid AND d.versao_atual)
    RETURNING 1
)
SELECT (SELECT count(*) FROM fornecedor_mudou)::int AS linhas, (SELECT count(*) FROM novas) AS versoes_novas;
