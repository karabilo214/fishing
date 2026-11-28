-- Runs once on an empty data volume.
-- Main database is created by POSTGRES_DB; a separate database is used by the test suite.
CREATE DATABASE fishing_testing OWNER fishing;

\connect fishing
CREATE EXTENSION IF NOT EXISTS postgis;

\connect fishing_testing
CREATE EXTENSION IF NOT EXISTS postgis;
