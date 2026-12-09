-- Consistency checks for the loaded data. Prints PASS/FAIL per rule and
-- raises ORA-20100 at the end if anything failed, so it can gate a CI job.
SET SERVEROUTPUT ON

DECLARE
    l_failed PLS_INTEGER := 0;

    PROCEDURE expect_zero (p_rule IN VARCHAR2, p_sql IN VARCHAR2) IS
        l_cnt NUMBER;
    BEGIN
        EXECUTE IMMEDIATE p_sql INTO l_cnt;
        IF l_cnt = 0 THEN
            DBMS_OUTPUT.PUT_LINE('PASS  ' || p_rule);
        ELSE
            DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_rule || ' (' || l_cnt || ' rows)');
            l_failed := l_failed + 1;
        END IF;
    END;
BEGIN
    expect_zero('running balance never drops below zero',
        'SELECT COUNT(*) FROM (
             SELECT SUM(signed_azn) OVER (PARTITION BY member_no ORDER BY event_ts, event_no) AS bal
               FROM wp_settled_flow)
          WHERE bal < -0.001');

    expect_zero('no wallet activity before signup',
        'SELECT COUNT(*) FROM wp_wallet_event e JOIN wp_member m ON m.member_no = e.member_no
          WHERE e.event_ts < m.signup_on');

    expect_zero('every P2P_OUT has a mirrored P2P_IN',
        'SELECT COUNT(*) FROM wp_wallet_event o
          WHERE o.kind_code = ''P2P_OUT''
            AND NOT EXISTS (SELECT 1 FROM wp_wallet_event i
                             WHERE i.kind_code = ''P2P_IN''
                               AND i.member_no = o.counterpart_no
                               AND i.counterpart_no = o.member_no
                               AND i.event_ts = o.event_ts
                               AND i.value_azn = o.value_azn)');

    expect_zero('cashback only from cashback merchants to verified wallets',
        'SELECT COUNT(*) FROM wp_wallet_event e
           JOIN wp_merchant mr ON mr.merchant_ref = e.merchant_ref
           JOIN wp_member m    ON m.member_no = e.member_no
          WHERE e.kind_code = ''CASHBACK''
            AND (mr.cashback_pct = 0 OR m.kyc_tier = ''BASIC'')');

    expect_zero('referrer joined before the member they referred',
        'SELECT COUNT(*) FROM wp_member m JOIN wp_member r ON r.member_no = m.referred_by
          WHERE r.signup_on > m.signup_on');

    expect_zero('monthly rollup closing balance matches event history',
        'SELECT COUNT(*) FROM wp_member_month mm
          WHERE ABS(mm.closing_balance - (SELECT NVL(SUM(f.signed_azn), 0) FROM wp_settled_flow f
                                           WHERE f.member_no = mm.member_no
                                             AND f.event_ts < ADD_MONTHS(mm.month_start, 1))) > 0.001');

    IF l_failed > 0 THEN
        RAISE_APPLICATION_ERROR(-20100, l_failed || ' data check(s) failed');
    END IF;
END;
/
