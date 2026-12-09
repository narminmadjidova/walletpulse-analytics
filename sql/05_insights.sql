-- WalletPulse: analysis queries.
-- Every query is standalone; run them one by one in SQL Developer (Ctrl+Enter)
-- or the whole file in SQL*Plus. "Cut-off" = the day after the last event.


-- 1. Monthly pulse: how many wallets actually spend, and with what.
SELECT TO_CHAR(TRUNC(event_ts, 'MM'), 'YYYY-MM')                              AS month_start,
       COUNT(DISTINCT CASE WHEN is_spend = 'Y' THEN member_no END)           AS spending_wallets,
       SUM(CASE WHEN is_spend = 'Y' THEN value_azn ELSE 0 END)               AS spend_azn,
       SUM(CASE WHEN kind_code IN ('TOPUP_CARD', 'TOPUP_CASH') THEN value_azn ELSE 0 END) AS topup_azn,
       SUM(CASE WHEN kind_code = 'CASHBACK' THEN value_azn ELSE 0 END)       AS cashback_azn,
       ROUND(SUM(CASE WHEN is_spend = 'Y' THEN value_azn END)
             / NULLIF(COUNT(CASE WHEN is_spend = 'Y' THEN 1 END), 0), 2)     AS avg_ticket_azn
  FROM wp_settled_flow
 GROUP BY TRUNC(event_ts, 'MM')
 ORDER BY month_start;


-- 2. Cash dependency by city: share of top-up money that arrives as cash
--    at terminals. High values = audience the card-linking campaign should target.
SELECT m.home_city,
       COUNT(DISTINCT f.member_no)                                                   AS wallets_topping_up,
       SUM(f.value_azn)                                                              AS topup_azn,
       ROUND(100 * SUM(CASE WHEN f.kind_code = 'TOPUP_CASH' THEN f.value_azn ELSE 0 END)
             / SUM(f.value_azn), 1)                                                  AS cash_share_pct
  FROM wp_settled_flow f
  JOIN wp_member m ON m.member_no = f.member_no
 WHERE f.kind_code IN ('TOPUP_CARD', 'TOPUP_CASH')
 GROUP BY m.home_city
 ORDER BY cash_share_pct DESC;


-- 3. Spend concentration (Herfindahl index over merchant categories).
--    FOCUSED wallets are basically single-purpose (e.g. only taxis).
WITH cat_spend AS (
    SELECT f.member_no, mr.mcc_group, SUM(f.value_azn) AS group_azn
      FROM wp_settled_flow f
      JOIN wp_merchant mr ON mr.merchant_ref = f.merchant_ref
     WHERE f.is_spend = 'Y'
     GROUP BY f.member_no, mr.mcc_group
), shares AS (
    SELECT member_no,
           mcc_group,
           group_azn,
           group_azn / SUM(group_azn) OVER (PARTITION BY member_no)                       AS cat_share,
           ROW_NUMBER() OVER (PARTITION BY member_no ORDER BY group_azn DESC, mcc_group) AS rn
      FROM cat_spend
), per_member AS (
    SELECT member_no,
           ROUND(SUM(cat_share * cat_share), 3)       AS hhi,
           MAX(CASE WHEN rn = 1 THEN mcc_group END)   AS top_group,
           ROUND(100 * MAX(CASE WHEN rn = 1 THEN cat_share END), 1) AS top_group_pct
      FROM shares
     GROUP BY member_no
)
SELECT CASE WHEN hhi >= 0.5 THEN 'FOCUSED'
            WHEN hhi >= 0.25 THEN 'MIXED'
            ELSE 'BROAD' END        AS spend_profile,
       COUNT(*)                     AS wallets,
       ROUND(AVG(hhi), 3)           AS avg_hhi,
       STATS_MODE(top_group)        AS most_common_top_group
  FROM per_member
 GROUP BY CASE WHEN hhi >= 0.5 THEN 'FOCUSED'
               WHEN hhi >= 0.25 THEN 'MIXED'
               ELSE 'BROAD' END
 ORDER BY avg_hhi DESC;


-- 4. Signup cohort retention: % of each 2026 cohort that spent in month 0..5
--    after joining. Earlier cohorts are skipped because their first months
--    fall before the data window.
WITH cohort AS (
    SELECT member_no, TRUNC(signup_on, 'MM') AS cohort_month
      FROM wp_member
     WHERE signup_on >= DATE '2026-01-01'
), activity AS (
    SELECT DISTINCT member_no, TRUNC(event_ts, 'MM') AS active_month
      FROM wp_settled_flow
     WHERE is_spend = 'Y'
), cohort_size AS (
    SELECT cohort_month, COUNT(*) AS members FROM cohort GROUP BY cohort_month
), grid AS (
    SELECT c.cohort_month,
           MONTHS_BETWEEN(a.active_month, c.cohort_month) AS month_offset,
           COUNT(DISTINCT c.member_no)                     AS active_members
      FROM cohort c
      JOIN activity a ON a.member_no = c.member_no AND a.active_month >= c.cohort_month
     GROUP BY c.cohort_month, MONTHS_BETWEEN(a.active_month, c.cohort_month)
)
SELECT *
  FROM (SELECT TO_CHAR(g.cohort_month, 'YYYY-MM') AS cohort,
               s.members                          AS cohort_size,
               g.month_offset,
               ROUND(100 * g.active_members / s.members) AS pct
          FROM grid g
          JOIN cohort_size s ON s.cohort_month = g.cohort_month)
 PIVOT (MAX(pct) FOR month_offset IN (0 AS m0, 1 AS m1, 2 AS m2, 3 AS m3, 4 AS m4, 5 AS m5))
 ORDER BY cohort;


-- 5. Dormancy as of cut-off and how much money sits in quiet wallets
--    (that balance is a liability on the e-money balance sheet).
WITH cutoff AS (
    SELECT TRUNC(MAX(event_ts)) + 1 AS asof FROM wp_wallet_event
), per_member AS (
    SELECT m.member_no,
           MAX(CASE WHEN f.is_spend = 'Y' THEN f.event_ts END) AS last_spend,
           NVL(SUM(f.signed_azn), 0)                           AS balance_azn
      FROM wp_member m
      LEFT JOIN wp_settled_flow f ON f.member_no = m.member_no
     GROUP BY m.member_no
)
SELECT CASE WHEN p.last_spend IS NULL THEN '4. NEVER_SPENT'
            WHEN c.asof - p.last_spend <= 30 THEN '1. ACTIVE (<=30d)'
            WHEN c.asof - p.last_spend <= 60 THEN '2. COOLING (31-60d)'
            ELSE '3. DORMANT (>60d)' END                AS bucket,
       COUNT(*)                                         AS wallets,
       ROUND(SUM(p.balance_azn), 2)                     AS balance_held_azn,
       ROUND(AVG(p.balance_azn), 2)                     AS avg_balance_azn
  FROM per_member p
 CROSS JOIN cutoff c
 GROUP BY CASE WHEN p.last_spend IS NULL THEN '4. NEVER_SPENT'
               WHEN c.asof - p.last_spend <= 30 THEN '1. ACTIVE (<=30d)'
               WHEN c.asof - p.last_spend <= 60 THEN '2. COOLING (31-60d)'
               ELSE '3. DORMANT (>60d)' END
 ORDER BY bucket;


-- 6. Payment reliability: failure and reversal rate of merchant payments
--    by channel and part of day. Uses the raw table, not the settled view.
SELECT channel,
       CASE WHEN TO_NUMBER(TO_CHAR(event_ts, 'HH24')) < 12 THEN '07-11'
            WHEN TO_NUMBER(TO_CHAR(event_ts, 'HH24')) < 18 THEN '12-17'
            ELSE '18-23' END                                               AS hour_band,
       COUNT(*)                                                            AS attempts,
       ROUND(100 * COUNT(CASE WHEN event_state = 'FAILED' THEN 1 END) / COUNT(*), 2)   AS failed_pct,
       ROUND(100 * COUNT(CASE WHEN event_state = 'REVERSED' THEN 1 END) / COUNT(*), 2) AS reversed_pct
  FROM wp_wallet_event
 WHERE kind_code = 'PURCHASE'
 GROUP BY channel,
          CASE WHEN TO_NUMBER(TO_CHAR(event_ts, 'HH24')) < 12 THEN '07-11'
               WHEN TO_NUMBER(TO_CHAR(event_ts, 'HH24')) < 18 THEN '12-17'
               ELSE '18-23' END
 ORDER BY channel, hour_band;


-- 7. Does cashback buy loyalty? Effective cashback rate and repeat-buyer share
--    per merchant, next to the category average.
WITH buyer AS (
    SELECT merchant_ref, member_no, COUNT(*) AS purchases
      FROM wp_settled_flow
     WHERE kind_code = 'PURCHASE'
     GROUP BY merchant_ref, member_no
), merchant_stats AS (
    SELECT mr.merchant_ref,
           mr.trade_name,
           mr.mcc_group,
           mr.cashback_pct,
           (SELECT SUM(value_azn) FROM wp_settled_flow x
             WHERE x.merchant_ref = mr.merchant_ref AND x.kind_code = 'PURCHASE') AS purchase_azn,
           (SELECT NVL(SUM(value_azn), 0) FROM wp_settled_flow x
             WHERE x.merchant_ref = mr.merchant_ref AND x.kind_code = 'CASHBACK') AS cashback_paid_azn,
           COUNT(b.member_no)                                                     AS buyers,
           COUNT(CASE WHEN b.purchases >= 3 THEN 1 END)                           AS repeat_buyers
      FROM wp_merchant mr
      JOIN buyer b ON b.merchant_ref = mr.merchant_ref
     GROUP BY mr.merchant_ref, mr.trade_name, mr.mcc_group, mr.cashback_pct
)
SELECT mcc_group,
       trade_name,
       cashback_pct,
       ROUND(100 * cashback_paid_azn / purchase_azn, 2)                 AS effective_cb_pct,
       buyers,
       ROUND(100 * repeat_buyers / buyers, 1)                           AS repeat_pct,
       ROUND(AVG(100 * repeat_buyers / buyers) OVER (PARTITION BY mcc_group), 1) AS group_repeat_pct
  FROM merchant_stats
 ORDER BY mcc_group, cashback_pct DESC;


-- 8. RFM segmentation of spending wallets (quintiles, 5 = best).
WITH cutoff AS (
    SELECT TRUNC(MAX(event_ts)) + 1 AS asof FROM wp_wallet_event
), base AS (
    SELECT f.member_no,
           c.asof - MAX(f.event_ts) AS days_since,
           COUNT(*)                 AS spend_count,
           SUM(f.value_azn)         AS spend_azn
      FROM wp_settled_flow f
     CROSS JOIN cutoff c
     WHERE f.is_spend = 'Y'
     GROUP BY f.member_no, c.asof
), scored AS (
    SELECT member_no, days_since, spend_count, spend_azn,
           NTILE(5) OVER (ORDER BY days_since DESC) AS r,
           NTILE(5) OVER (ORDER BY spend_count)     AS f,
           NTILE(5) OVER (ORDER BY spend_azn)       AS m
      FROM base
)
SELECT CASE WHEN r >= 4 AND f >= 4 AND m >= 4 THEN 'CHAMPIONS'
            WHEN r >= 3 AND f >= 3            THEN 'LOYAL'
            WHEN r <= 2 AND f >= 3            THEN 'AT_RISK'
            WHEN r >= 4 AND f <= 2            THEN 'NEW_OR_LIGHT'
            ELSE 'HIBERNATING' END         AS rfm_segment,
       COUNT(*)                            AS wallets,
       ROUND(AVG(days_since))              AS avg_days_since,
       ROUND(AVG(spend_count))             AS avg_payments,
       ROUND(AVG(spend_azn), 2)            AS avg_spend_azn
  FROM scored
 GROUP BY CASE WHEN r >= 4 AND f >= 4 AND m >= 4 THEN 'CHAMPIONS'
               WHEN r >= 3 AND f >= 3            THEN 'LOYAL'
               WHEN r <= 2 AND f >= 3            THEN 'AT_RISK'
               WHEN r >= 4 AND f <= 2            THEN 'NEW_OR_LIGHT'
               ELSE 'HIBERNATING' END
 ORDER BY avg_spend_azn DESC;


-- 9. Referral quality: spend in the first 90 days, referred vs organic.
--    Only members whose full 90 days are inside the data window.
WITH cutoff AS (
    SELECT TRUNC(MAX(event_ts)) + 1 AS asof FROM wp_wallet_event
), eligible AS (
    SELECT m.member_no,
           m.signup_on,
           CASE WHEN m.referred_by IS NULL THEN 'ORGANIC' ELSE 'REFERRED' END AS source
      FROM wp_member m
     CROSS JOIN cutoff c
     WHERE m.signup_on >= DATE '2026-01-01'
       AND m.signup_on + 90 <= c.asof
)
SELECT e.source,
       COUNT(*)                                                           AS members,
       ROUND(AVG(NVL(s.spend_90d, 0)), 2)                                 AS avg_spend_90d,
       ROUND(100 * COUNT(s.member_no) / COUNT(*), 1)                      AS activated_pct
  FROM eligible e
  LEFT JOIN (SELECT f.member_no, SUM(f.value_azn) AS spend_90d
               FROM wp_settled_flow f
               JOIN eligible e2 ON e2.member_no = f.member_no
              WHERE f.is_spend = 'Y'
                AND f.event_ts < e2.signup_on + 90
              GROUP BY f.member_no) s
         ON s.member_no = e.member_no
 GROUP BY e.source;


-- 10. Wallets funded by friends: P2P money covers more than 40% of spend.
SELECT f.member_no,
       MAX(m.birth_year)                                                    AS birth_year,
       SUM(CASE WHEN f.kind_code = 'P2P_IN' THEN f.value_azn ELSE 0 END)    AS p2p_in_azn,
       SUM(CASE WHEN f.is_spend = 'Y' THEN f.value_azn ELSE 0 END)          AS spend_azn,
       ROUND(100 * SUM(CASE WHEN f.kind_code = 'P2P_IN' THEN f.value_azn ELSE 0 END)
             / NULLIF(SUM(CASE WHEN f.is_spend = 'Y' THEN f.value_azn ELSE 0 END), 0), 1) AS p2p_cover_pct
  FROM wp_settled_flow f
  JOIN wp_member m ON m.member_no = f.member_no
 GROUP BY f.member_no
HAVING SUM(CASE WHEN f.kind_code = 'P2P_IN' THEN f.value_azn ELSE 0 END)
       > 0.4 * SUM(CASE WHEN f.is_spend = 'Y' THEN f.value_azn ELSE 0 END)
 ORDER BY p2p_cover_pct DESC;


-- 11. Early warning from the monthly rollup: spend fell below half of the
--     member's own trailing 3-month average (needs 3 full months of history).
WITH trend AS (
    SELECT member_no,
           month_start,
           spend_azn,
           AVG(spend_azn) OVER (PARTITION BY member_no ORDER BY month_start
                                ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING) AS trailing_avg,
           COUNT(*) OVER (PARTITION BY member_no ORDER BY month_start
                          ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING)       AS months_seen
      FROM wp_member_month
)
SELECT member_no,
       TO_CHAR(month_start, 'YYYY-MM')  AS month_start,
       spend_azn,
       ROUND(trailing_avg, 2)            AS trailing_avg_azn,
       ROUND(100 * (spend_azn - trailing_avg) / trailing_avg, 1) AS change_pct
  FROM trend
 WHERE months_seen = 3
   AND trailing_avg >= 50
   AND spend_azn < 0.5 * trailing_avg
   AND month_start = (SELECT MAX(month_start) FROM wp_member_month)
 ORDER BY change_pct;
