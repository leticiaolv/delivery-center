# Delivery Center: unit economics de uma operação de last-mile

> 🚧 **Projeto em andamento.** Qualidade dos dados ✅ · modelagem em SQL ✅ · próxima: dashboard no Power BI.

**Pergunta de negócio:** *onde a operação de entregas ganha e onde perde dinheiro, e quais pedidos têm risco de cancelamento antes de saírem do hub?*

**Stack:** Python (pandas, seaborn) · SQL (DuckDB) · Power BI · scikit-learn · Streamlit · IA generativa (RAG + text-to-SQL)

---

## Os dados

[Delivery Center: Food & Goods orders in Brazil](https://www.kaggle.com/datasets/nosbielcs/brazilian-delivery-center) (Kaggle): cerca de **369 mil pedidos** processados entre janeiro e abril de 2021 por uma plataforma que conecta lojistas e marketplaces a uma rede de hubs e entregadores em São Paulo, Rio de Janeiro, Curitiba e Porto Alegre.

São 7 tabelas em modelo floco de neve: `orders`, `payments`, `deliveries`, `drivers`, `stores`, `hubs` e `channels`.

As definições que não estão no dicionário do dataset foram tiradas das respostas do autor na aba *Discussion* do Kaggle (por exemplo: `order_delivery_fee` é o que o cliente paga pela entrega e `order_delivery_cost` é o que o entregador recebe).

> Os CSVs **não estão neste repositório**: a licença do dataset não permite redistribuição. Veja abaixo como baixá-los.

## Principais achados até agora

Das etapas de qualidade dos dados ([`02_qualidade_dados.ipynb`](notebooks/02_qualidade_dados.ipynb)) e de modelagem ([`03_sql.ipynb`](notebooks/03_sql.ipynb)):

**1. Os horários estão em UTC, e não no horário de Brasília.** O dataset não informa o fuso, mas os picos de pedidos caem às 15h e às 22h-23h. Convertidos para UTC-3, eles vão para **12h (almoço) e 19h-20h (jantar)**. A correção muda o dia de **32 mil pedidos (8,7%)**.

| Como veio no dado | No horário de Brasília |
|---|---|
| ![Pedidos por hora em UTC](imagens/pedidos_por_hora_utc.png) | ![Pedidos por hora no horário de Brasília](imagens/pedidos_por_hora_brasilia.png) |

**2. Distâncias de até 7.251 km não são entregas de longa distância.** A hipótese foi testada: acima de 100 km, 92% dos pedidos são de comida, entregues em ~23 minutos e sem entregador registrado, e as distâncias se repetem por loja, o que indica erro na coordenada do cadastro da loja. Já a faixa de **10 a 50 km é legítima**: 97% são produtos (*goods*), com ciclo de ~18 horas, uma operação diferente da entrega de comida.

**3. Vários pagamentos por pedido não são parcelamento.** Em 97,9% dos casos são métodos combinados, sobretudo **ONLINE + VOUCHER** (86%). Por isso, juntar `orders` com `payments` sem agregar antes duplicaria pedidos e inflaria o faturamento.

**4. A conciliação financeira é boa.** 97,1% dos pedidos batem ao centavo com os pagamentos. Entre os divergentes, a maioria foi paga a menos (mediana de -R$ 5,90), o que sugere descontos não registrados no pedido.

**5. 36% dos pedidos têm frete grátis, e é ele que faz a entrega dar prejuízo.** Com frete pago, a taxa dos clientes supera o custo dos entregadores em R$ 466 mil. Com frete grátis, os R$ 920 mil pagos aos entregadores ficam com a operação: **a entrega fecha os quatro meses com prejuízo de R$ 454 mil** (detalhes em [`03_sql.ipynb`](notebooks/03_sql.ipynb)).

O notebook 02 termina com uma tabela de **12 problemas encontrados e a decisão de tratamento de cada um**. Princípio adotado: nenhum dado é apagado nem inventado; cada problema vira uma *flag*, e cada métrica usa só os registros válidos para ela.

## Estrutura

```
delivery-center/
├── notebooks/
│   ├── 01_exploracao.ipynb        # leitura das 7 tabelas e primeiro reconhecimento
│   ├── 02_qualidade_dados.ipynb   # diagnóstico de qualidade e decisões de tratamento
│   └── 03_sql.ipynb               # execução e conferência das camadas SQL
├── sql/
│   ├── 01_raw.sql                 # carga dos CSVs, sem tratamento
│   ├── 02_staging.sql             # 7 views stg_: fuso corrigido, categorias traduzidas e flags
│   └── 03_marts.sql               # modelo estrela: fct_pedidos, fct_pagamentos, fct_entregas e dimensões
├── imagens/                       # gráficos usados neste README
├── environment.yml                # ambiente Python (Anaconda)
└── data/                          # fora do repositório: CSVs do Kaggle, banco DuckDB e Parquet para o Power BI
```

## Como reproduzir

1. Crie o ambiente (Anaconda):
   ```
   conda env create -f environment.yml
   conda activate delivery-center
   ```
2. Baixe o dataset no [Kaggle](https://www.kaggle.com/datasets/nosbielcs/brazilian-delivery-center) e extraia os 7 CSVs em `data/raw/`.
3. Abra os notebooks em ordem, com o kernel do ambiente `delivery-center`. O `03_sql.ipynb` recria o banco do zero e gera os arquivos Parquet em `data/powerbi/`.

## Próximas etapas

- [x] Exploração inicial
- [x] Diagnóstico de qualidade dos dados
- [x] Camada raw em SQL (DuckDB)
- [x] Camada staging: 7 tabelas com fuso corrigido, categorias em português e flags de qualidade
- [x] Modelo estrela (camada *marts*), exportado em Parquet para o Power BI
- [ ] Dashboard no Power BI: visões executiva, logística e financeira
- [ ] Modelo de previsão de cancelamento (scikit-learn)
- [ ] Relatório de achados: metodologia, decisões de qualidade, resultados, limitações e recomendações
- [ ] Agente de IA "Pergunte aos dados" (Streamlit): RAG sobre o relatório de achados para perguntas de contexto e text-to-SQL sobre o modelo estrela para perguntas numéricas, mostrando a consulta usada
- [ ] Botão no dashboard do Power BI que abre o agente

---

**Letícia Oliveira** · [LinkedIn](https://www.linkedin.com/in/leticia-olvr/) · [GitHub](https://github.com/leticiaolv)
