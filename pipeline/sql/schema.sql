
CREATE TABLE IF NOT EXISTS company (
  cik   char(10) PRIMARY KEY,
  name  text NOT NULL,
  kind  text NOT NULL CHECK (kind IN ('llc', 'vault'))
);

CREATE TABLE IF NOT EXISTS filing (
  accession_number  char(20) PRIMARY KEY,
  cik               char(10) NOT NULL REFERENCES company,
  form              text NOT NULL,
  filing_date       date NOT NULL,
  report_date       date,
  primary_document  text,
  document_url      text,
  filing_index_url  text
);


CREATE TABLE IF NOT EXISTS document (
  document_id       bigserial PRIMARY KEY,
  accession_number  char(20) NOT NULL REFERENCES filing,
  file_name         text NOT NULL,
  is_primary        boolean NOT NULL DEFAULT false,
  size_bytes        integer,
  s3_key            text NOT NULL UNIQUE,
  UNIQUE (accession_number, file_name)
);


CREATE TABLE IF NOT EXISTS issuer (
  issuer_id  serial PRIMARY KEY,
  cik        char(10) NOT NULL REFERENCES company,
  series     text NOT NULL DEFAULT '',
  name       text NOT NULL,
  UNIQUE (cik, series)
);

CREATE TABLE IF NOT EXISTS artist (
  artist_id  serial PRIMARY KEY,
  name       text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS artwork (
  issuer_id        integer PRIMARY KEY REFERENCES issuer,
  artist_id        integer REFERENCES artist,
  title            text,
  execution_year   smallint,
  dimensions_text  text,
  height_cm        numeric,
  width_cm         numeric
);

CREATE TABLE IF NOT EXISTS offering (
  issuer_id                    integer PRIMARY KEY REFERENCES issuer,
  offering_accession           char(20) REFERENCES filing,  
  terms_accession              char(20) REFERENCES filing,  
  incorporation_date           date,
  date_initial_1a              date,
  date_sec_qualification       date,
  date_offering_launch         date,
  date_1z                      date,
  offering_status              text,
  purchase_date                date,
  purchase_type                text,
  purchase_price               numeric,
  purchase_currency            char(3),
  purchase_price_usd           numeric,
  acquisition_cost             numeric,
  true_up                      numeric,
  class_a_shares_offered       integer,
  price_per_class_a_share      numeric,
  aggregate_offering           numeric,
  class_b_shares_masterworks   integer,
  class_b_aggregate_cash_cost  numeric
);


CREATE TABLE IF NOT EXISTS lifecycle (
  issuer_id                        integer PRIMARY KEY REFERENCES issuer,
  offering_closing_date            date,
  consignment_date                 date,
  sale_agreement_date              date,
  sale_announcement_date           date,
  sale_closing_date                date,
  cash_received_date               date,
  distribution_reported_date       date,
  dissolution_date                 date,
  buyer                            text,
  sale_price                       numeric,
  net_liquidation_proceeds         numeric,
  total_class_a_outstanding        integer,
  class_b_profit_share             numeric,
  distributable_per_class_a_share  numeric,
  irr                              numeric,
  llc_liquidated                   boolean
);

CREATE TABLE IF NOT EXISTS extraction_value (
  value_id     bigserial PRIMARY KEY,
  issuer_id    integer NOT NULL REFERENCES issuer,
  step         text NOT NULL CHECK (step IN ('offering', 'lifecycle', 'vault')),
  field        text,                          
  value        text,
  decision     text NOT NULL CHECK (decision IN ('kept', 'rejected', 'ignored', 'replaced', 'warning', 'missing')),
  note         text,                          
  document_id  bigint REFERENCES document,
  source_text  text                           
);

CREATE INDEX IF NOT EXISTS filing_cik_form_date_idx ON filing (cik, form, filing_date);
CREATE INDEX IF NOT EXISTS filing_form_date_idx ON filing (form, filing_date);
CREATE INDEX IF NOT EXISTS artwork_artist_idx ON artwork (artist_id);
CREATE INDEX IF NOT EXISTS lifecycle_sale_date_idx ON lifecycle (sale_agreement_date);
CREATE INDEX IF NOT EXISTS extraction_issuer_field_idx ON extraction_value (issuer_id, field);
CREATE INDEX IF NOT EXISTS extraction_decision_idx ON extraction_value (decision);
CREATE INDEX IF NOT EXISTS extraction_document_idx ON extraction_value (document_id);

DROP VIEW IF EXISTS dashboard;
CREATE VIEW dashboard AS
SELECT

  i.issuer_id,
  i.name                                AS issuer,
  c.name                                AS company,
  c.kind                                AS company_kind, 
  NULLIF(i.series, '')                  AS vault_series,


  a.name                                AS artist,
  w.title,
  w.execution_year,
  w.dimensions_text,


  o.purchase_date,
  o.purchase_type,
  o.purchase_price,
  o.purchase_currency,
  COALESCE(o.purchase_price_usd,
           CASE WHEN o.purchase_currency = 'USD' OR o.purchase_currency IS NULL
                THEN o.purchase_price END) AS purchase_price_usd,
  o.acquisition_cost,
  o.true_up,
  o.class_a_shares_offered,
  o.price_per_class_a_share,
  o.aggregate_offering,
  o.date_sec_qualification,
  o.date_offering_launch,
  l.offering_closing_date,
  o.offering_status,


  l.consignment_date,
  l.sale_agreement_date,
  l.sale_closing_date,
  EXTRACT(YEAR FROM COALESCE(l.sale_agreement_date, l.sale_closing_date))::int AS sale_year,
  l.buyer,
  l.sale_price,
  l.net_liquidation_proceeds,
  l.distributable_per_class_a_share,
  l.irr,
  l.llc_liquidated,


  (l.sale_price IS NOT NULL OR l.sale_agreement_date IS NOT NULL) AS is_sold,
  ROUND(l.sale_price / NULLIF(COALESCE(o.purchase_price_usd, o.purchase_price), 0), 2) AS sale_multiple,
  ROUND((COALESCE(l.sale_closing_date, l.sale_agreement_date) - o.purchase_date) / 365.25, 1) AS holding_years,
  ROUND(l.distributable_per_class_a_share / NULLIF(o.price_per_class_a_share, 0) - 1, 3) AS share_return

FROM issuer i
JOIN company c        USING (cik)
LEFT JOIN artwork w   USING (issuer_id)
LEFT JOIN artist a    USING (artist_id)
LEFT JOIN offering o  USING (issuer_id)
LEFT JOIN lifecycle l USING (issuer_id);
