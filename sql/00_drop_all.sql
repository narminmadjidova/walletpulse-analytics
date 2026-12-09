-- Removes every WalletPulse object so run_all.sql can start clean.
-- Missing objects are ignored (ORA-00942 / ORA-04043).
BEGIN
    FOR obj IN (SELECT 'VIEW wp_settled_flow' AS ddl FROM dual
                UNION ALL SELECT 'PROCEDURE wp_refresh_all_months' FROM dual
                UNION ALL SELECT 'PROCEDURE wp_refresh_member_month' FROM dual
                UNION ALL SELECT 'TABLE wp_member_month PURGE' FROM dual
                UNION ALL SELECT 'TABLE wp_wallet_event PURGE' FROM dual
                UNION ALL SELECT 'TABLE wp_member PURGE' FROM dual
                UNION ALL SELECT 'TABLE wp_merchant PURGE' FROM dual
                UNION ALL SELECT 'TABLE wp_event_kind PURGE' FROM dual)
    LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP ' || obj.ddl;
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE NOT IN (-942, -4043) THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/
