-- Full build in SQL*Plus / SQLcl:   @run_all.sql
-- In SQL Developer: open this file and press F5 (Run Script).
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET ECHO OFF FEEDBACK OFF

PROMPT Creating tables...
@@sql/01_tables.sql
PROMPT Loading lookup data...
@@sql/02_event_kinds.sql
PROMPT Loading members, merchants and ~22k wallet events (takes a little while)...
@@sql/03_wallet_events.sql
PROMPT Building monthly rollup...
@@sql/04_member_month.sql
PROMPT Running data checks...
@@sql/06_data_checks.sql

SET FEEDBACK ON
PROMPT Done. Open sql/05_insights.sql for the analysis queries.
