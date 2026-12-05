-- =====================================================================
-- CAMADA RAW (bruta)
-- Carrega os 7 CSVs do Kaggle exatamente como vieram, sem nenhum tratamento.
-- É a "foto" da fonte: se uma regra de tratamento mudar no futuro,
-- as camadas seguintes são refeitas a partir daqui, sem reler os CSVs.
--
-- Os caminhos são só o nome do arquivo: o notebook 03 configura a pasta
-- data/raw como local de busca (file_search_path) antes de rodar este script.
-- =====================================================================

-- CREATE OR REPLACE: cria a tabela; se ela já existir, substitui.
-- Assim o script pode ser executado quantas vezes for preciso, sem erro.

-- read_csv(): função do DuckDB que lê um CSV direto no FROM,
-- detectando separador, cabeçalho e tipo de cada coluna.

-- Tabelas em UTF-8 (a codificação padrão)
CREATE OR REPLACE TABLE raw_channels   AS SELECT * FROM read_csv('channels.csv');
CREATE OR REPLACE TABLE raw_deliveries AS SELECT * FROM read_csv('deliveries.csv');
CREATE OR REPLACE TABLE raw_drivers    AS SELECT * FROM read_csv('drivers.csv');
CREATE OR REPLACE TABLE raw_orders     AS SELECT * FROM read_csv('orders.csv');
CREATE OR REPLACE TABLE raw_payments   AS SELECT * FROM read_csv('payments.csv');

-- hubs e stores estão em Latin-1 (descoberto no notebook 01).
-- Sem informar a codificação, "SÃO PAULO" viraria um texto corrompido.
CREATE OR REPLACE TABLE raw_hubs       AS SELECT * FROM read_csv('hubs.csv',   encoding = 'latin-1');
CREATE OR REPLACE TABLE raw_stores     AS SELECT * FROM read_csv('stores.csv', encoding = 'latin-1');
