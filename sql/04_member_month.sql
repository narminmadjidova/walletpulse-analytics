-- Monthly rollup per wallet. Re-runnable: MERGE overwrites the month it touches.

CREATE OR REPLACE PROCEDURE wp_refresh_member_month (p_month IN DATE) IS
    l_from DATE;
    l_to   DATE;
BEGIN
    IF p_month IS NULL THEN
        RAISE_APPLICATION_ERROR(-20001, 'wp_refresh_member_month: month is required');
    END IF;

    l_from := TRUNC(p_month, 'MM');
    l_to   := ADD_MONTHS(l_from, 1);

    MERGE INTO wp_member_month t
    USING (
        SELECT m.member_no,
               NVL(SUM(CASE WHEN f.event_ts >= l_from AND f.signed_azn > 0 THEN f.signed_azn END), 0)  AS inflow_azn,
               NVL(SUM(CASE WHEN f.event_ts >= l_from AND f.signed_azn < 0 THEN -f.signed_azn END), 0) AS outflow_azn,
               NVL(SUM(CASE WHEN f.event_ts >= l_from AND f.is_spend = 'Y' THEN f.value_azn END), 0)  AS spend_azn,
               COUNT(CASE WHEN f.event_ts >= l_from AND f.is_spend = 'Y' THEN 1 END)                  AS spend_count,
               NVL(SUM(CASE WHEN f.event_ts >= l_from AND f.kind_code = 'CASHBACK' THEN f.value_azn END), 0) AS cashback_azn,
               NVL(MAX(fl.failed_count), 0)                                                            AS failed_count,
               -- balance carries over from earlier months, so no lower bound here
               NVL(SUM(f.signed_azn), 0)                                                               AS closing_balance
          FROM wp_member m
          LEFT JOIN wp_settled_flow f
                 ON f.member_no = m.member_no
                AND f.event_ts < l_to
          LEFT JOIN (SELECT member_no, COUNT(*) AS failed_count
                       FROM wp_wallet_event
                      WHERE event_state = 'FAILED'
                        AND event_ts >= l_from
                        AND event_ts < l_to
                      GROUP BY member_no) fl
                 ON fl.member_no = m.member_no
         WHERE m.signup_on < l_to
         GROUP BY m.member_no
    ) s
    ON (t.member_no = s.member_no AND t.month_start = l_from)
    WHEN MATCHED THEN UPDATE
        SET t.inflow_azn      = s.inflow_azn,
            t.outflow_azn     = s.outflow_azn,
            t.spend_azn       = s.spend_azn,
            t.spend_count     = s.spend_count,
            t.cashback_azn    = s.cashback_azn,
            t.failed_count    = s.failed_count,
            t.closing_balance = s.closing_balance,
            t.refreshed_at    = SYSDATE
    WHEN NOT MATCHED THEN INSERT
        (member_no, month_start, inflow_azn, outflow_azn, spend_azn, spend_count,
         cashback_azn, failed_count, closing_balance, refreshed_at)
        VALUES
        (s.member_no, l_from, s.inflow_azn, s.outflow_azn, s.spend_azn, s.spend_count,
         s.cashback_azn, s.failed_count, s.closing_balance, SYSDATE);
END wp_refresh_member_month;
/

CREATE OR REPLACE PROCEDURE wp_refresh_all_months IS
BEGIN
    FOR r IN (SELECT DISTINCT TRUNC(event_ts, 'MM') AS month_start
                FROM wp_wallet_event
               ORDER BY 1)
    LOOP
        wp_refresh_member_month(r.month_start);
    END LOOP;
    COMMIT;
END wp_refresh_all_months;
/

BEGIN
    wp_refresh_all_months;
END;
/
