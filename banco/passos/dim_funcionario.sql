CREATE TEMP TABLE funcionario_mudou ON COMMIT DROP AS
SELECT f.businessentityid FROM ods.funcionario f, controle.janela() j
WHERE f._capturado_em > j.corte_inicio AND f._capturado_em <= j.corte_fim
UNION
SELECT p.businessentityid FROM ods.pessoa p, controle.janela() j
WHERE p._capturado_em > j.corte_inicio AND p._capturado_em <= j.corte_fim;

UPDATE dw.dim_funcionario d SET excluido_origem = true
FROM funcionario_mudou m JOIN ods.funcionario f USING (businessentityid)
WHERE f._excluido AND d.funcionario_id = m.businessentityid AND NOT d.excluido_origem;

WITH gravados AS (
    INSERT INTO dw.dim_funcionario AS d (funcionario_id, nome_completo, cargo, data_admissao, em_atividade)
    SELECT f.businessentityid,
           COALESCE(concat_ws(' ', p.firstname, NULLIF(p.middlename, ''), p.lastname), 'Sem nome'),
           COALESCE(f.jobtitle, '-'), f.hiredate, COALESCE(f.currentflag, false)
    FROM funcionario_mudou m
    JOIN ods.funcionario f ON f.businessentityid = m.businessentityid AND NOT f._excluido
    LEFT JOIN ods.pessoa p ON p.businessentityid = f.businessentityid AND NOT p._excluido
    ON CONFLICT (funcionario_id) DO UPDATE
        SET nome_completo = EXCLUDED.nome_completo, cargo = EXCLUDED.cargo,
            data_admissao = EXCLUDED.data_admissao, em_atividade = EXCLUDED.em_atividade,
            excluido_origem = false
        WHERE (d.nome_completo, d.cargo, d.data_admissao, d.em_atividade, d.excluido_origem)
              IS DISTINCT FROM
              (EXCLUDED.nome_completo, EXCLUDED.cargo, EXCLUDED.data_admissao, EXCLUDED.em_atividade, false)
    RETURNING 1
)
SELECT count(*)::int AS linhas FROM gravados;
