
from pathlib import Path

import duckdb
import pandas as pd


# --------------------------------------------------
# PATHS AND CONFIGURATION
# --------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parents[2]

CSV_PATH = (
    PROJECT_ROOT
    / "data"
    / "processed"
    / "src"
    / "src_top1000_cleaned.csv"
)

DB_DIR = PROJECT_ROOT / "data" / "processed"
DB_DIR.mkdir(parents=True, exist_ok=True)

DB_PATH = DB_DIR / "armenia_business_pulse.duckdb"

TABLE_NAME = "src_taxpayer_snapshots"


# --------------------------------------------------
# DATA CONFIGURATION
# --------------------------------------------------

EXPECTED_COLUMNS = [
    "snapshot_period",
    "rank",
    "tax_id",
    "company_name",
    "location",
    "total_payments",
    "tax_authority_payments",
    "customs_authority_payments",
    "profit_tax",
    "income_tax",
    "vat",
    "excise_tax",
    "other_taxes_fees",
    "vat_excise_refunds",
    "source_file",
    "source_file_hash",
    "extracted_at",
    "source_excel_row",
    "company_name_changed",
]

NUMERIC_COLUMNS = [
    "rank",
    "total_payments",
    "tax_authority_payments",
    "customs_authority_payments",
    "profit_tax",
    "income_tax",
    "vat",
    "excise_tax",
    "other_taxes_fees",
    "vat_excise_refunds",
    "source_excel_row",
]


# --------------------------------------------------
# CREATE DATABASE TABLE
# --------------------------------------------------

def create_table(con):
    """Create the main SRC snapshots table."""

    con.execute("""
        CREATE TABLE IF NOT EXISTS src_taxpayer_snapshots (

            snapshot_period VARCHAR NOT NULL,
            rank INTEGER NOT NULL,
            tax_id VARCHAR NOT NULL,
            company_name VARCHAR NOT NULL,
            location VARCHAR,

            total_payments DOUBLE,
            tax_authority_payments DOUBLE,
            customs_authority_payments DOUBLE,

            profit_tax DOUBLE,
            income_tax DOUBLE,
            vat DOUBLE,
            excise_tax DOUBLE,
            other_taxes_fees DOUBLE,
            vat_excise_refunds DOUBLE,

            source_file VARCHAR,
            source_file_hash VARCHAR,
            extracted_at TIMESTAMP,
            source_excel_row INTEGER,

            company_name_changed BOOLEAN,

            PRIMARY KEY (snapshot_period, tax_id)
        );
    """)


# --------------------------------------------------
# LOAD AND PREPARE CSV
# --------------------------------------------------

def load_csv():
    """Read and prepare the cleaned SRC CSV file."""

    if not CSV_PATH.exists():
        raise FileNotFoundError(
            f"Processed CSV not found: {CSV_PATH}"
        )

    print(f"Reading CSV: {CSV_PATH.name}")

    # Preserve tax IDs as strings.
    df = pd.read_csv(
        CSV_PATH,
        dtype={"tax_id": "string"},
    )

    # Check required columns.
    missing_columns = [
        column
        for column in EXPECTED_COLUMNS
        if column not in df.columns
    ]

    if missing_columns:
        raise ValueError(
            f"Missing columns in CSV: {missing_columns}"
        )

    # Keep only the expected columns in the correct order.
    df = df[EXPECTED_COLUMNS].copy()

    # Clean key fields.
    df["snapshot_period"] = (
        df["snapshot_period"]
        .astype("string")
        .str.strip()
    )

    df["tax_id"] = (
        df["tax_id"]
        .astype("string")
        .str.strip()
    )

    # Validate tax IDs.
    invalid_tax_ids = ~df["tax_id"].str.fullmatch(
        r"\d{8}",
        na=False,
    )

    if invalid_tax_ids.any():
        raise ValueError(
            f"Invalid tax IDs found: "
            f"{invalid_tax_ids.sum()}"
        )

    # Check missing key values.
    if df["snapshot_period"].isna().any():
        raise ValueError("Missing snapshot_period values.")

    if df["tax_id"].isna().any():
        raise ValueError("Missing tax_id values.")

    # Check composite key uniqueness.
    duplicate_keys = df.duplicated(
        subset=["snapshot_period", "tax_id"]
    )

    if duplicate_keys.any():
        raise ValueError(
            f"Duplicate composite keys found: "
            f"{duplicate_keys.sum()}"
        )

    # Convert numeric columns.
    for column in NUMERIC_COLUMNS:
        original_values = df[column].copy()

        df[column] = pd.to_numeric(
            df[column],
            errors="coerce",
        )

        invalid_values = (
            original_values.notna()
            & df[column].isna()
        )

        if invalid_values.any():
            raise ValueError(
                f"Invalid numeric values in {column}: "
                f"{invalid_values.sum()}"
            )

    # Convert timestamp.
    df["extracted_at"] = pd.to_datetime(
        df["extracted_at"],
        errors="coerce",
    )

    # Convert boolean values.
    if not pd.api.types.is_bool_dtype(
        df["company_name_changed"]
    ):
        df["company_name_changed"] = (
            df["company_name_changed"]
            .astype("string")
            .str.lower()
            .map({
                "true": True,
                "false": False,
            })
        )

    if df["company_name_changed"].isna().any():
        raise ValueError(
            "Invalid company_name_changed values."
        )

    print(f"Rows loaded from CSV: {len(df):,}")

    return df


# --------------------------------------------------
# LOAD DATA INTO DUCKDB
# --------------------------------------------------

def load_into_duckdb(df):
    """
    Load snapshots into DuckDB.

    Existing snapshots are replaced.
    Other snapshots remain untouched.
    """

    print(f"\nConnecting to DuckDB: {DB_PATH.name}")

    con = duckdb.connect(str(DB_PATH))

    try:
        create_table(con)

        # Register DataFrame as a temporary DuckDB relation.
        con.register("src_df", df)

        try:
            con.execute("BEGIN TRANSACTION")

            # Remove existing versions of incoming snapshots.
            con.execute("""
                DELETE FROM src_taxpayer_snapshots
                WHERE snapshot_period IN (
                    SELECT DISTINCT snapshot_period
                    FROM src_df
                );
            """)

            # Insert the refreshed snapshots.
            con.execute("""
                INSERT INTO src_taxpayer_snapshots
                SELECT
                    snapshot_period,
                    CAST(rank AS INTEGER),
                    tax_id,
                    company_name,
                    location,

                    CAST(total_payments AS DOUBLE),
                    CAST(tax_authority_payments AS DOUBLE),
                    CAST(customs_authority_payments AS DOUBLE),

                    CAST(profit_tax AS DOUBLE),
                    CAST(income_tax AS DOUBLE),
                    CAST(vat AS DOUBLE),
                    CAST(excise_tax AS DOUBLE),
                    CAST(other_taxes_fees AS DOUBLE),
                    CAST(vat_excise_refunds AS DOUBLE),

                    source_file,
                    source_file_hash,
                    CAST(extracted_at AS TIMESTAMP),
                    CAST(source_excel_row AS INTEGER),

                    CAST(company_name_changed AS BOOLEAN)

                FROM src_df;
            """)

            con.execute("COMMIT")

        except Exception:
            con.execute("ROLLBACK")
            raise

        finally:
            con.unregister("src_df")

        print("\nData successfully loaded into DuckDB.")

        # Display total row count.
        total_rows = con.execute("""
            SELECT COUNT(*)
            FROM src_taxpayer_snapshots;
        """).fetchone()[0]

        print(f"Total rows in database: {total_rows:,}")

        # Display snapshot summary.
        summary = con.execute("""
            SELECT
                snapshot_period,
                COUNT(*) AS total_companies,
                MIN(rank) AS min_rank,
                MAX(rank) AS max_rank,
                ROUND(
                    SUM(total_payments),
                    2
                ) AS total_payments

            FROM src_taxpayer_snapshots

            GROUP BY snapshot_period

            ORDER BY snapshot_period;
        """).df()

        print("\nSnapshot summary:")
        print(summary.to_string(index=False))

        # Check composite key uniqueness.
        duplicate_count = con.execute("""
            SELECT COUNT(*)
            FROM (
                SELECT
                    snapshot_period,
                    tax_id,
                    COUNT(*) AS row_count

                FROM src_taxpayer_snapshots

                GROUP BY
                    snapshot_period,
                    tax_id

                HAVING COUNT(*) > 1
            );
        """).fetchone()[0]

        print(
            f"\nDuplicate composite keys: {duplicate_count}"
        )

        if duplicate_count != 0:
            raise ValueError(
                "Duplicate composite keys detected in database."
            )

    finally:
        con.close()

    print("\nDuckDB connection closed.")


# --------------------------------------------------
# MAIN
# --------------------------------------------------

def main():

    print("=" * 60)
    print("ARMENIA BUSINESS PULSE")
    print("SRC DUCKDB STORAGE")
    print("=" * 60)

    df = load_csv()

    load_into_duckdb(df)

    print("\n" + "=" * 60)
    print("STORAGE PROCESS COMPLETED")
    print("=" * 60)


if __name__ == "__main__":
    main()
