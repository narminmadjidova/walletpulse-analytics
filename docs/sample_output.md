# Sample output

Captured from Oracle Database 11g Express Edition 11.2.0.2 (SQL*Plus, `LINESIZE 200`) after running `run_all.sql`
on the default dataset (`--seed 2026 --members 180`). Different seed = different numbers.

## 1. Monthly pulse

```text
MONTH_S SPENDING_WALLETS  SPEND_AZN  TOPUP_AZN CASHBACK_AZN AVG_TICKET_AZN
------- ---------------- ---------- ---------- ------------ --------------
2026-01               87   30923.15      34810        99.71          30.35
2026-02               91   30031.93      31990       118.14           29.5
2026-03              111   37824.43      38870       151.36          29.39
2026-04              121   43454.86      44600       197.72          29.99
2026-05              124    44373.1      45650       164.18          29.54
2026-06              129    46678.5      48640       181.08          29.92
2026-07              135   50502.21      52980       193.26           30.1
2026-08              137   50217.25      51210       193.07          30.58
2026-09              130   45749.17      47550       198.03          29.33
```

## 2. Cash dependency by city

```text
HOME_CITY                      WALLETS_TOPPING_UP  TOPUP_AZN CASH_SHARE_PCT
------------------------------ ------------------ ---------- --------------
Quba                                           11      26710           33.8
Mingachevir                                     7      21690           33.8
Shaki                                           4      10040             33
Lankaran                                       11      26870           32.8
Shirvan                                        13      26310           28.2
Ganja                                          16      32850           25.5
Sumqayit                                       22      47960           17.4
Baku                                           87     203870           10.1
```

## 3. Spend concentration (HHI)

```text
SPEND_P    WALLETS    AVG_HHI MOST_COMMON_TOP_GROU
------- ---------- ---------- --------------------
FOCUSED         15       .586 GROCERY
MIXED          137       .357 GROCERY
BROAD           21       .226 FOOD_DELIVERY
```

## 4. Signup cohort retention, % active in month N

```text
COHORT  COHORT_SIZE         M0         M1         M2         M3         M4         M5
------- ----------- ---------- ---------- ---------- ---------- ---------- ----------
2026-01          13         92        100         92         92         85         85
2026-02          11         73        100        100         82         82         82
2026-03          22         91        100         91         91         82         77
2026-04          13         92        100        100         92         92         77
2026-05          11         91        100        100        100         91
2026-06          11         73         91         91         91
2026-07           8        100         88         88
2026-08           9         78         89
```

## 5. Dormancy and balance held

```text
BUCKET                 WALLETS BALANCE_HELD_AZN AVG_BALANCE_AZN
------------------- ---------- ---------------- ---------------
1. ACTIVE (<=30d)          130          5741.75           44.17
2. COOLING (31-60d)          8           236.06           29.51
3. DORMANT (>60d)           35             1435              41
4. NEVER_SPENT               7                0               0
```

## 6. Payment reliability by channel / hour band

```text
CHANNEL    HOUR_   ATTEMPTS FAILED_PCT REVERSED_PCT
---------- ----- ---------- ---------- ------------
APP        07-11       2113       2.41         1.04
APP        12-17       3490       2.26          .95
APP        18-23       4330       2.59          .79
WEB        07-11        364       3.57         1.65
WEB        12-17        628       2.07          .32
WEB        18-23        737       1.76         1.22
```

## 7. Cashback vs repeat buyers

```text
MCC_GROUP            TRADE_NAME                                                   CASHBACK_PCT EFFECTIVE_CB_PCT     BUYERS REPEAT_PCT GROUP_REPEAT_PCT
-------------------- ------------------------------------------------------------ ------------ ---------------- ---------- ---------- ----------------
ENTERTAINMENT        Kino Gecesi                                                             5             3.71         92       78.3             76.9
ENTERTAINMENT        Oyun Zonasi                                                             0                0         94       75.5             76.9
FOOD_DELIVERY        Tez Catdir                                                              4             2.72         89       67.4             68.2
FOOD_DELIVERY        Lezzet Qutusu                                                           0                0         84         69             68.2
FUEL                 Benzin Plus                                                            .5              .37        117       80.3             81.7
FUEL                 Yanacaq Noqtesi                                                         0                0        112         83             81.7
GROCERY              Yasil Sebet Market                                                      1              .76        162         79               80
GROCERY              Kend Bazari Online                                                      0                0        158       77.8               80
GROCERY              Gunluk Erzaq 24                                                         0                0        153         83               80
PHARMACY             Saglam Aptek                                                            0                0         87       73.6             74.7
PHARMACY             Dermanlar Evi                                                           0                0         91       75.8             74.7
RIDE_HAILING         Duz Yol Taxi                                                            3             2.08         74       85.1             87.8
RIDE_HAILING         Sheher Ride                                                             0                0         73       90.4             87.8
```

## 8. RFM segments

```text
RFM_SEGMENT     WALLETS AVG_DAYS_SINCE AVG_PAYMENTS AVG_SPEND_AZN
------------ ---------- -------------- ------------ -------------
CHAMPIONS            40              1          119       3626.65
LOYAL                41              2           95       2811.56
AT_RISK              22             41           94        2726.4
NEW_OR_LIGHT         12              0           45       1289.31
HIBERNATING          58             87           25        757.97
```

## 9. Referral quality (first 90 days)

```text
SOURCE      MEMBERS AVG_SPEND_90D ACTIVATED_PCT
-------- ---------- ------------- -------------
ORGANIC          69        959.64           100
REFERRED         13          1062           100
```

## 10. Wallets funded by P2P transfers

```text
 MEMBER_NO BIRTH_YEAR P2P_IN_AZN  SPEND_AZN P2P_COVER_PCT
---------- ---------- ---------- ---------- -------------
      1065       1998         70      57.31         122.1
      1109       1965        100      89.53         111.7
      1031       1975         45      57.23          78.6
      1163       2007        425     595.62          71.4
      1082       2004        645    1314.83          49.1
      1148       2006        490    1093.62          44.8
      1074       2006        785    1784.11            44
      1059       2000        540    1264.65          42.7
```

## 11. Spend drop vs trailing 3-month average (latest month)

```text
 MEMBER_NO MONTH_S  SPEND_AZN TRAILING_AVG_AZN CHANGE_PCT
---------- ------- ---------- ---------------- ----------
      1018 2026-09          0           480.99       -100
      1143 2026-09          0           329.28       -100
      1131 2026-09          0           152.22       -100
      1145 2026-09          0           169.32       -100
      1039 2026-09          0           402.18       -100
      1147 2026-09          0           420.22       -100
      1053 2026-09          0           147.43       -100
      1063 2026-09          0           379.72       -100
      1076 2026-09          0           155.89       -100
      1082 2026-09          0           190.25       -100
      1089 2026-09          0           114.64       -100
      1096 2026-09          0            159.3       -100
      1170 2026-09          0           337.67       -100
      1103 2026-09          0            60.01       -100
      1106 2026-09          0            99.46       -100
      1116 2026-09          0           357.98       -100
      1126 2026-09          0           426.79       -100
      1050 2026-09     131.97           432.35      -69.5
      1123 2026-09     209.48           551.02        -62
      1014 2026-09     195.04           493.37      -60.5
      1098 2026-09     212.26           498.65      -57.4
      1041 2026-09     272.73           598.16      -54.4
      1160 2026-09      55.86           122.58      -54.4
      1144 2026-09     225.55            473.3      -52.3
```
