CREATE TEMP TABLE produto_mudou ON COMMIT DROP AS
SELECT p.productid FROM ods.produto p, controle.janela() j
WHERE p._capturado_em > j.corte_inicio AND p._capturado_em <= j.corte_fim
UNION
SELECT p.productid FROM ods.produto p
JOIN ods.subcategoria s ON s.productsubcategoryid = p.productsubcategoryid, controle.janela() j
WHERE s._capturado_em > j.corte_inicio AND s._capturado_em <= j.corte_fim
UNION
SELECT p.productid FROM ods.produto p
JOIN ods.subcategoria s ON s.productsubcategoryid = p.productsubcategoryid
JOIN ods.categoria c ON c.productcategoryid = s.productcategoryid, controle.janela() j
WHERE c._capturado_em > j.corte_inicio AND c._capturado_em <= j.corte_fim;

UPDATE dw.dim_produto d SET excluido_origem = true
FROM produto_mudou m JOIN ods.produto p USING (productid)
WHERE p._excluido AND d.produto_id = m.productid AND NOT d.excluido_origem;

WITH gravados AS (
    INSERT INTO dw.dim_produto AS d (produto_id, codigo, nome, cor, categoria, subcategoria,
                                     origem_produto, custo_padrao, preco_lista)
    SELECT p.productid, p.productnumber, p.name, COALESCE(p.color, 'Sem cor'),
           COALESCE(c.name, 'Sem categoria'), COALESCE(s.name, 'Sem subcategoria'),
           CASE WHEN p.makeflag THEN 'Fabricado' ELSE 'Comprado' END,
           p.standardcost, p.listprice
    FROM produto_mudou m
    JOIN ods.produto p ON p.productid = m.productid AND NOT p._excluido
    LEFT JOIN ods.subcategoria s ON s.productsubcategoryid = p.productsubcategoryid AND NOT s._excluido
    LEFT JOIN ods.categoria c ON c.productcategoryid = s.productcategoryid AND NOT c._excluido
    ON CONFLICT (produto_id) DO UPDATE
        SET codigo = EXCLUDED.codigo, nome = EXCLUDED.nome, cor = EXCLUDED.cor,
            categoria = EXCLUDED.categoria, subcategoria = EXCLUDED.subcategoria,
            origem_produto = EXCLUDED.origem_produto, custo_padrao = EXCLUDED.custo_padrao,
            preco_lista = EXCLUDED.preco_lista, excluido_origem = false
        WHERE (d.codigo, d.nome, d.cor, d.categoria, d.subcategoria, d.origem_produto,
               d.custo_padrao, d.preco_lista, d.excluido_origem)
              IS DISTINCT FROM
              (EXCLUDED.codigo, EXCLUDED.nome, EXCLUDED.cor, EXCLUDED.categoria, EXCLUDED.subcategoria,
               EXCLUDED.origem_produto, EXCLUDED.custo_padrao, EXCLUDED.preco_lista, false)
    RETURNING 1
)
SELECT count(*)::int AS linhas FROM gravados;
