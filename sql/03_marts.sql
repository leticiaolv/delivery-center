-- =====================================================================
-- CAMADA MARTS (modelo estrela)
-- Tabelas finais, prontas para o Power BI:
--   fatos (fct_):      eventos com valores. pedidos, pagamentos e entregas
--   dimensões (dim_):  cadastros usados como filtro. lojas, canais e entregadores
-- É aqui que as tabelas são juntadas, e por isso é aqui que fica a regra
-- mais importante do notebook 02 (decisão 1): pagamentos e entregas são
-- AGREGADOS POR PEDIDO antes de qualquer join, para não duplicar pedidos.
-- =====================================================================


-- ---------------------------------------------------------------------
-- dim_lojas: lojas já com os dados do hub (cidade, estado).
-- Na fonte, loja -> hub é um "floco de neve"; aqui ele é achatado para
-- que filtrar por cidade no Power BI passe por um relacionamento só.
-- LEFT JOIN: nenhuma loja some, mesmo que faltasse o hub.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE dim_lojas AS
SELECT
    s.store_id,
    s.store_name,
    s.segmento,
    s.preco_plano,
    s.store_latitude,
    s.store_longitude,
    s.flag_sem_coordenada,
    s.hub_id,
    h.hub_name,
    h.hub_city    AS cidade,
    h.hub_state   AS estado
FROM stg_stores AS s
LEFT JOIN stg_hubs AS h USING (hub_id);


-- ---------------------------------------------------------------------
-- dim_canais: canais de venda
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE dim_canais AS
SELECT * FROM stg_channels;


-- ---------------------------------------------------------------------
-- dim_entregadores: entregadores + um registro "Não identificado" (id -1)
-- para as entregas sem entregador (decisão 5). Assim essas entregas
-- aparecem com nome no dashboard, em vez de um item "(Em branco)".
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE dim_entregadores AS
SELECT driver_id, modal, tipo_entregador FROM stg_drivers
UNION ALL
SELECT -1, 'Não identificado', 'Não identificado';


-- ---------------------------------------------------------------------
-- fct_pagamentos: 1 linha por pagamento
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE fct_pagamentos AS
SELECT * FROM stg_payments;


-- ---------------------------------------------------------------------
-- fct_entregas: 1 linha por entrega, com o entregador vazio trocado por -1
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE fct_entregas AS
SELECT
    * REPLACE (COALESCE(driver_id, -1) AS driver_id)   -- REPLACE: mantém todas as colunas, trocando só esta
FROM stg_deliveries;


-- ---------------------------------------------------------------------
-- fct_pedidos: 1 linha por pedido, com o resumo de pagamentos e entregas
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE fct_pedidos AS
WITH
-- 1) Resumo dos pagamentos: vira 1 linha por pedido ANTES do join
pagamentos_por_pedido AS (
    SELECT
        order_id,
        COUNT(*)                                              AS qtd_pagamentos,
        SUM(payment_amount)                                   AS total_pago,
        SUM(payment_fee)                                      AS total_taxa_pagamento,
        SUM(payment_amount) FILTER (WHERE flag_voucher)       AS valor_pago_voucher,
        BOOL_OR(flag_voucher)                                 AS usou_voucher,   -- verdadeiro se ALGUM pagamento foi voucher
        BOOL_OR(flag_estorno)                                 AS teve_estorno
    FROM stg_payments
    GROUP BY order_id
),
-- 2) Resumo das entregas: também 1 linha por pedido
entregas_por_pedido AS (
    SELECT
        order_id,
        COUNT(*)                                                       AS qtd_entregas,
        SUM(distancia_km) FILTER (WHERE NOT flag_distancia_invalida)   AS distancia_km,   -- só distâncias válidas (decisão 7)
        BOOL_OR(flag_distancia_invalida)                               AS flag_distancia_invalida,
        BOOL_OR(flag_sem_entregador)                                   AS flag_entrega_sem_entregador
    FROM stg_deliveries
    GROUP BY order_id
)
-- 3) Junta os resumos ao pedido. Como os dois já têm 1 linha por pedido,
--    o resultado continua com exatamente 1 linha por pedido
SELECT
    o.*,

    -- Indicadores de negócio
    o.order_status = 'CANCELED'                               AS pedido_cancelado,
    o.order_delivery_fee = 0                                  AS frete_gratis,
    o.order_delivery_fee - o.order_delivery_cost              AS margem_entrega,     -- taxa do cliente - custo do entregador

    -- Resumo dos pagamentos
    COALESCE(p.qtd_pagamentos, 0)                             AS qtd_pagamentos,
    p.total_pago,
    p.total_taxa_pagamento,
    p.valor_pago_voucher,
    COALESCE(p.usou_voucher, FALSE)                           AS usou_voucher,
    COALESCE(p.teve_estorno, FALSE)                           AS teve_estorno,

    -- Resumo das entregas
    COALESCE(e.qtd_entregas, 0)                               AS qtd_entregas,
    e.distancia_km,
    COALESCE(e.flag_distancia_invalida, FALSE)                AS flag_distancia_invalida,
    COALESCE(e.flag_entrega_sem_entregador, FALSE)            AS flag_entrega_sem_entregador,

    -- Flags que dependem de mais de uma tabela (decisões 3, 4 e 10)
    p.order_id IS NULL                                        AS flag_sem_pagamento,
    e.order_id IS NULL                                        AS flag_sem_entrega,
    p.total_pago - (o.order_amount + o.order_delivery_fee)    AS diferenca_pagamento, -- pago - esperado
    COALESCE(ABS(p.total_pago - (o.order_amount + o.order_delivery_fee)) >= 0.01, FALSE)
                                                              AS flag_divergencia_pagamento
FROM stg_orders AS o
LEFT JOIN pagamentos_por_pedido AS p USING (order_id)
LEFT JOIN entregas_por_pedido   AS e USING (order_id);
