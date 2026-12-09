-- WalletPulse schema. Oracle 11g XE (no identity columns, no FETCH FIRST).

CREATE TABLE wp_event_kind (
    kind_code    VARCHAR2(12) CONSTRAINT wp_event_kind_pk PRIMARY KEY,
    kind_title   VARCHAR2(60) NOT NULL,
    flow_sign    NUMBER(1)    NOT NULL CONSTRAINT wp_event_kind_sign_ck CHECK (flow_sign IN (-1, 1)),
    is_spend     CHAR(1)      DEFAULT 'N' NOT NULL CONSTRAINT wp_event_kind_spend_ck CHECK (is_spend IN ('Y', 'N'))
);

CREATE TABLE wp_merchant (
    merchant_ref  VARCHAR2(8)  CONSTRAINT wp_merchant_pk PRIMARY KEY,
    trade_name    VARCHAR2(60) NOT NULL,
    mcc_group     VARCHAR2(20) NOT NULL,
    cashback_pct  NUMBER(4,2)  DEFAULT 0 NOT NULL CONSTRAINT wp_merchant_cb_ck CHECK (cashback_pct BETWEEN 0 AND 20)
);

CREATE TABLE wp_member (
    member_no    NUMBER(8)    CONSTRAINT wp_member_pk PRIMARY KEY,
    signup_on    DATE         NOT NULL,
    home_city    VARCHAR2(30) NOT NULL,
    kyc_tier     VARCHAR2(10) NOT NULL CONSTRAINT wp_member_tier_ck CHECK (kyc_tier IN ('BASIC', 'VERIFIED', 'PLUS')),
    birth_year   NUMBER(4)    NOT NULL CONSTRAINT wp_member_birth_ck CHECK (birth_year BETWEEN 1930 AND 2010),
    referred_by  NUMBER(8)    CONSTRAINT wp_member_referrer_fk REFERENCES wp_member (member_no)
);

CREATE TABLE wp_wallet_event (
    event_no        NUMBER(10)    CONSTRAINT wp_wallet_event_pk PRIMARY KEY,
    member_no       NUMBER(8)     NOT NULL CONSTRAINT wp_event_member_fk REFERENCES wp_member (member_no),
    kind_code       VARCHAR2(12)  NOT NULL CONSTRAINT wp_event_kind_fk REFERENCES wp_event_kind (kind_code),
    merchant_ref    VARCHAR2(8)   CONSTRAINT wp_event_merchant_fk REFERENCES wp_merchant (merchant_ref),
    counterpart_no  NUMBER(8)     CONSTRAINT wp_event_counterpart_fk REFERENCES wp_member (member_no),
    event_ts        DATE          NOT NULL,
    value_azn       NUMBER(10,2)  NOT NULL CONSTRAINT wp_event_value_ck CHECK (value_azn > 0),
    channel         VARCHAR2(10)  NOT NULL CONSTRAINT wp_event_channel_ck CHECK (channel IN ('APP', 'WEB', 'TERMINAL')),
    event_state     VARCHAR2(10)  NOT NULL CONSTRAINT wp_event_state_ck CHECK (event_state IN ('DONE', 'FAILED', 'REVERSED')),
    -- merchant-facing kinds must name a merchant, P2P must name the other wallet
    CONSTRAINT wp_event_merchant_ck CHECK (
        (kind_code IN ('PURCHASE', 'BILL_PAY', 'CASHBACK') AND merchant_ref IS NOT NULL)
        OR (kind_code NOT IN ('PURCHASE', 'BILL_PAY', 'CASHBACK') AND merchant_ref IS NULL)
    ),
    CONSTRAINT wp_event_p2p_ck CHECK (
        (kind_code IN ('P2P_IN', 'P2P_OUT') AND counterpart_no IS NOT NULL AND counterpart_no <> member_no)
        OR (kind_code NOT IN ('P2P_IN', 'P2P_OUT') AND counterpart_no IS NULL)
    )
);

CREATE INDEX wp_event_member_ts_ix ON wp_wallet_event (member_no, event_ts);
CREATE INDEX wp_event_merchant_ix  ON wp_wallet_event (merchant_ref);
CREATE INDEX wp_event_kind_ix      ON wp_wallet_event (kind_code, event_state);

-- Monthly rollup filled by wp_refresh_member_month (04_member_month.sql)
CREATE TABLE wp_member_month (
    member_no        NUMBER(8)    NOT NULL CONSTRAINT wp_mm_member_fk REFERENCES wp_member (member_no),
    month_start      DATE         NOT NULL,
    inflow_azn       NUMBER(12,2) NOT NULL,
    outflow_azn      NUMBER(12,2) NOT NULL,
    spend_azn        NUMBER(12,2) NOT NULL,
    spend_count      NUMBER(6)    NOT NULL,
    cashback_azn     NUMBER(10,2) NOT NULL,
    failed_count     NUMBER(6)    NOT NULL,
    closing_balance  NUMBER(12,2) NOT NULL,
    refreshed_at     DATE         DEFAULT SYSDATE NOT NULL,
    CONSTRAINT wp_member_month_pk PRIMARY KEY (member_no, month_start)
);

-- Signed, settled movements only. Most analysis starts here.
CREATE OR REPLACE VIEW wp_settled_flow AS
SELECT e.event_no,
       e.member_no,
       e.kind_code,
       k.is_spend,
       e.merchant_ref,
       e.event_ts,
       e.channel,
       e.value_azn,
       e.value_azn * k.flow_sign AS signed_azn
  FROM wp_wallet_event e
  JOIN wp_event_kind k ON k.kind_code = e.kind_code
 WHERE e.event_state = 'DONE';
