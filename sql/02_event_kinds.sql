-- Lookup of wallet movement types. flow_sign drives every balance calculation,
-- so a new movement type only needs a row here, not a code change.
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('TOPUP_CARD', 'Top-up from bank card', 1, 'N');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('TOPUP_CASH', 'Cash top-up at payment terminal', 1, 'N');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('P2P_IN', 'Transfer received from another wallet', 1, 'N');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('CASHBACK', 'Merchant cashback credit', 1, 'N');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('PURCHASE', 'Payment to merchant', -1, 'Y');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('BILL_PAY', 'Utility / telecom bill', -1, 'Y');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('P2P_OUT', 'Transfer sent to another wallet', -1, 'N');
INSERT INTO wp_event_kind (kind_code, kind_title, flow_sign, is_spend) VALUES ('WITHDRAW', 'Cash-out to card / terminal', -1, 'N');
COMMIT;
