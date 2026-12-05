-- =====================================================================
-- CAMADA STAGING (preparação)
-- Uma view stg_ por fonte, ainda com 1 linha por registro original,
-- mas com fuso horário corrigido, colunas derivadas e flags de qualidade.
-- As regras vêm das decisões documentadas no notebook 02_qualidade_dados.
--
-- VIEW, e não TABLE: a view é uma consulta salva, recalculada a cada uso.
-- Não ocupa espaço extra e está sempre sincronizada com a camada raw.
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
CREATE OR REPLACE VIEW stg_orders AS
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

    -- Flags de qualidade (verdadeiro = registro com problema naquela métrica).
    -- COALESCE(..., FALSE) garante que a flag nunca fique vazia: sem informação = sem problema detectado
    order_amount > 5000                                  AS flag_valor_extremo,      -- decisão 6
    COALESCE(order_metric_cycle_time > 24 * 60, FALSE)   AS flag_ciclo_invalido,     -- decisão 8: ciclo acima de 24 h
    order_delivery_cost IS NULL                          AS flag_sem_custo_entrega,  -- decisão 9

    -- Decisão 8 (continuação): tempos impossíveis.
    -- LEAST devolve o menor valor da lista, ignorando os vazios. Se o menor for negativo,
    -- alguma métrica de tempo é negativa; se alguma etapa for anterior à criação, o relógio falhou
    COALESCE(LEAST(order_metric_collected_time, order_metric_paused_time, order_metric_production_time,
                   order_metric_walking_time, order_metric_expediton_speed_time,
                   order_metric_transit_time, order_metric_cycle_time) < 0, FALSE)
    OR COALESCE(LEAST(order_moment_accepted, order_moment_ready, order_moment_collected,
                      order_moment_in_expedition, order_moment_delivering, order_moment_delivered,
                      order_moment_finished) < order_moment_created, FALSE)
                                                         AS flag_tempo_inconsistente
FROM pedidos;


-- ---------------------------------------------------------------------
-- stg_payments: pagamentos (1 pedido pode ter vários: ex. voucher + online)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW stg_payments AS
SELECT
    payment_id,
    payment_order_id                   AS order_id,       -- é sempre igual a order_id (notebook 02, seção 2)
    payment_amount,
    payment_fee,                                          -- taxa cobrada pelo meio de pagamento
    payment_method,
    payment_status,

    -- Agrupa os 15 métodos em poucas categorias, mais fáceis de ler num dashboard
    CASE
        WHEN payment_method LIKE 'VOUCHER%'                          THEN 'Voucher'
        WHEN payment_method = 'ONLINE'                               THEN 'Online'
        WHEN payment_method IN ('CREDIT', 'CREDIT_STORE',
                                'INSTALLMENT_CREDIT_STORE')          THEN 'Cartão de crédito'
        WHEN payment_method IN ('DEBIT', 'DEBIT_STORE')              THEN 'Cartão de débito'
        WHEN payment_method = 'MEAL_BENEFIT'                         THEN 'Vale-refeição'
        WHEN payment_method = 'MONEY'                                THEN 'Dinheiro'
        ELSE 'Outros'      -- PAYMENT_LINK, BANK_TRANSFER_DC, STORE_DIRECT_PAYMENT
    END                                AS grupo_pagamento,

    payment_method LIKE 'VOUCHER%'     AS flag_voucher,
    payment_status = 'CHARGEBACK'      AS flag_estorno     -- pagamento contestado e devolvido
FROM raw_payments;


-- ---------------------------------------------------------------------
-- stg_deliveries: entregas (1 pedido pode ter mais de uma)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW stg_deliveries AS
SELECT
    delivery_id,
    delivery_order_id                          AS order_id,   -- é sempre igual a order_id
    driver_id,
    delivery_status,
    delivery_distance_meters,
    delivery_distance_meters / 1000.0          AS distancia_km,

    -- Faixas de distância usadas no teste de hipótese do notebook 02 (seção 5.1)
    CASE
        WHEN delivery_distance_meters IS NULL       THEN 'Sem informação'
        WHEN delivery_distance_meters <= 10000      THEN 'Até 10 km'
        WHEN delivery_distance_meters <= 50000      THEN '10 a 50 km'
        WHEN delivery_distance_meters <= 100000     THEN '50 a 100 km'
        ELSE 'Acima de 100 km'
    END                                        AS faixa_distancia,

    -- Decisão 7: acima de 100 km é erro de coordenada da loja, não entrega real
    COALESCE(delivery_distance_meters > 100000, FALSE)  AS flag_distancia_invalida,
    -- Decisão 5: entrega sem entregador identificado
    driver_id IS NULL                                   AS flag_sem_entregador
FROM raw_deliveries;


-- ---------------------------------------------------------------------
-- Cadastros (futuras dimensões): traduz as categorias para o dashboard
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW stg_drivers AS
SELECT
    driver_id,
    CASE driver_modal WHEN 'MOTOBOY' THEN 'Moto' WHEN 'BIKER' THEN 'Bicicleta' END     AS modal,
    CASE driver_type  WHEN 'FREELANCE' THEN 'Freelancer'
                      WHEN 'LOGISTIC OPERATOR' THEN 'Operador logístico' END          AS tipo_entregador
FROM raw_drivers;

CREATE OR REPLACE VIEW stg_stores AS
SELECT
    store_id,
    hub_id,
    TRIM(store_name)                           AS store_name,       -- remove espaços sobrando no fim do nome
    CASE store_segment WHEN 'FOOD' THEN 'Comida' WHEN 'GOOD' THEN 'Produtos' END   AS segmento,
    store_plan_price                           AS preco_plano,      -- mensalidade paga pela loja (vazia em 115 lojas)
    store_latitude,
    store_longitude,
    store_latitude IS NULL OR store_longitude IS NULL   AS flag_sem_coordenada
FROM raw_stores;

CREATE OR REPLACE VIEW stg_hubs AS
SELECT
    hub_id,
    hub_name,
    hub_city,
    hub_state,
    hub_latitude,
    hub_longitude
FROM raw_hubs;

CREATE OR REPLACE VIEW stg_channels AS
SELECT
    channel_id,
    channel_name,
    CASE channel_type WHEN 'MARKETPLACE' THEN 'Marketplace' WHEN 'OWN CHANNEL' THEN 'Canal próprio' END   AS tipo_canal
FROM raw_channels;
