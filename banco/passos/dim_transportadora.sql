CREATE TEMP TABLE transportadora_mudou ON COMMIT DROP AS
SELECT o.* FROM ods.transportadora o, controle.janela() j
WHERE o._capturado_em > j.corte_inicio AND o._capturado_em <= j.corte_fim;

UPDATE dw.dim_transportadora d SET excluido_origem = true
FROM transportadora_mudou m
WHERE m._excluido AND d.transportadora_id = m.shipmethodid AND NOT d.excluido_origem;

WITH gravadas AS (
    INSERT INTO dw.dim_transportadora AS d (transportadora_id, nome, taxa_base, taxa_por_libra)
    SELECT shipmethodid, name, shipbase, shiprate
    FROM transportadora_mudou WHERE NOT _excluido
    ON CONFLICT (transportadora_id) DO UPDATE
        SET nome = EXCLUDED.nome, taxa_base = EXCLUDED.taxa_base,
            taxa_por_libra = EXCLUDED.taxa_por_libra, excluido_origem = false
        WHERE (d.nome, d.taxa_base, d.taxa_por_libra, d.excluido_origem)
              IS DISTINCT FROM (EXCLUDED.nome, EXCLUDED.taxa_base, EXCLUDED.taxa_por_libra, false)
    RETURNING 1
)
SELECT count(*)::int AS linhas FROM gravadas;
