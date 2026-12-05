-- =====================================================================
-- CAMADA STAGING (preparação)
-- Uma tabela stg_ por fonte, ainda com 1 linha por registro original,
-- mas com fuso horário corrigido, colunas derivadas e flags de qualidade.
-- As regras vêm das decisões documentadas no notebook 02_qualidade_dados.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Macro (uma "função" reutilizável em SQL): converte um horário UTC
-- para o horário de Brasília.
--   1) timezone('UTC', ts): declara que o horário sem fuso está em UTC
--      (o resultado passa a ser do tipo TIMESTAMPTZ, com fuso)
--   2) timezone('America/Sao_Paulo', ...): converte para Brasília e
--      devolve um horário comum (sem fuso), já no horário local
-- Em 2021 o Brasil não tinha horário de verão, e os 4 hubs ficam no mesmo
-- fuso (UTC-3), então a conversão é a mesma para todos os pedidos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE MACRO utc_para_brasilia(ts) AS
    timezone('America/Sao_Paulo', timezone('UTC', ts));


-- ---------------------------------------------------------------------
-- stg_orders: pedidos
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE stg_orders AS
WITH pedidos AS (
    SELECT
        -- Identificação e status
        order_id,
        store_id,
        channel_id,
        order_status,

        -- Valores (R$)
        order_amount,                  -- valor dos itens do pedido
        order_delivery_fee,            -- taxa de entrega paga pelo CLIENTE (0 = frete grátis)
        order_delivery_cost,           -- valor pago ao ENTREGADOR

        -- Etapas do pedido, convertidas de UTC para o horário de Brasília (decisão 12)
        utc_para_brasilia(order_moment_created)       AS order_moment_created,
        utc_para_brasilia(order_moment_accepted)      AS order_moment_accepted,
        utc_para_brasilia(order_moment_ready)         AS order_moment_ready,
        utc_para_brasilia(order_moment_collected)     AS order_moment_collected,
        utc_para_brasilia(order_moment_in_expedition) AS order_moment_in_expedition,
        utc_para_brasilia(order_moment_delivering)    AS order_moment_delivering,
        utc_para_brasilia(order_moment_delivered)     AS order_moment_delivered,  -- 95% vazio (decisão 2)
        utc_para_brasilia(order_moment_finished)      AS order_moment_finished,   -- fim oficial do pedido

        -- Métricas de tempo (em minutos). São durações, então o fuso não as afeta
        order_metric_collected_time,
        order_metric_paused_time,
        order_metric_production_time,
        order_metric_walking_time,
        order_metric_expediton_speed_time,
        order_metric_transit_time,
        order_metric_cycle_time
    FROM raw_orders
)
SELECT
    *,

    -- Data, hora e mês recalculados a partir do horário de Brasília.
    -- As colunas originais order_created_* estão em UTC e não são usadas.
    CAST(order_moment_created AS DATE)  AS data_pedido,
    hour(order_moment_created)          AS hora_pedido,
    month(order_moment_created)         AS mes_pedido,
    isodow(order_moment_created)        AS dia_semana,   -- 1 = segunda ... 7 = domingo

    -- Flags de qualidade (verdadeiro = registro com problema naquela métrica)
    order_amount > 5000                 AS flag_valor_extremo,      -- decisão 6
    order_metric_cycle_time > 24 * 60   AS flag_ciclo_invalido,     -- decisão 8: ciclo acima de 24 h
    order_delivery_cost IS NULL         AS flag_sem_custo_entrega   -- decisão 9
FROM pedidos;
