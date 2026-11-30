WITH datas AS (
    SELECT orderdate::date AS d FROM ods.pedido_cabecalho
    UNION ALL SELECT shipdate::date FROM ods.pedido_cabecalho
    UNION ALL SELECT duedate::date  FROM ods.pedido_item
), faixa AS (
    SELECT make_date(extract(year FROM min(d))::int, 1, 1)   AS inicio,
           make_date(extract(year FROM max(d))::int, 12, 31) AS fim
    FROM datas
), novos AS (
    INSERT INTO dw.dim_calendario
    SELECT to_char(g, 'YYYYMMDD')::int, g::date,
           extract(year FROM g), CASE WHEN extract(month FROM g) <= 6 THEN 1 ELSE 2 END,
           extract(quarter FROM g), extract(month FROM g),
           (ARRAY['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto',
                  'Setembro','Outubro','Novembro','Dezembro'])[extract(month FROM g)::int],
           to_char(g, 'YYYY-MM'), extract(day FROM g), extract(isodow FROM g),
           (ARRAY['Segunda-feira','Terça-feira','Quarta-feira','Quinta-feira','Sexta-feira',
                  'Sábado','Domingo'])[extract(isodow FROM g)::int],
           extract(isodow FROM g) >= 6
    FROM faixa, generate_series(faixa.inicio, faixa.fim, interval '1 day') AS g
    WHERE faixa.inicio IS NOT NULL
    ON CONFLICT (data_sk) DO NOTHING
    RETURNING 1
)
SELECT count(*)::int AS linhas FROM novos;
