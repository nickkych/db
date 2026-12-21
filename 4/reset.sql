\set ON_ERROR_STOP on
\encoding UTF8
DROP SCHEMA IF EXISTS kuban_sales CASCADE;
\ir schema.sql
\ir seed.sql
\ir generated_test_data.sql
