CREATE OR REPLACE VIEW vw_consumo AS
SELECT
    l.id AS leitura_id,
    h.ligacao_id,
    l.hidrometro_id,
    l.referencia,
    l.data_leitura,
    l.origem,
    l.valor
        - LAG(l.valor) OVER w
        + CASE
            WHEN l.virada THEN (POWER(10, h.digitos))::INTEGER
            ELSE 0
          END AS consumo
FROM leitura l
JOIN hidrometro h ON h.id = l.hidrometro_id
WHERE l.status = 'VALIDA'
WINDOW w AS (PARTITION BY l.hidrometro_id ORDER BY l.data_leitura, l.id);

CREATE OR REPLACE VIEW vw_consumo_mensal AS
SELECT
    ligacao_id,
    referencia,
    SUM(consumo)::INTEGER AS consumo,
    BOOL_OR(origem = 'ESTIMADA') AS estimado
FROM vw_consumo
WHERE consumo IS NOT NULL
GROUP BY ligacao_id, referencia;