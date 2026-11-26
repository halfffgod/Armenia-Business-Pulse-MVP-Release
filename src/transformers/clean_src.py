
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import re

import numpy as np
import pandas as pd


# --------------------------------------------------
# 1. PATHS AND CONFIGURATION
# --------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parents[2]

RAW_DIR = PROJECT_ROOT / "data" / "raw" / "src"
OUTPUT_DIR = PROJECT_ROOT / "data" / "processed" / "src"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


# Official SRC Excel column order
COLUMNS = [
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
]

AMOUNT_COLUMNS = COLUMNS[4:]


# --------------------------------------------------
# 2. HELPER FUNCTIONS
# --------------------------------------------------

def calculate_hash(file_path):
    """Calculate SHA-256 hash of the original file."""

    sha256 = hashlib.sha256()

    with open(file_path, "rb") as file:
        for chunk in iter(lambda: file.read(8192), b""):
            sha256.update(chunk)

    return sha256.hexdigest()


def clean_text(value):
    """Trim text and normalize repeated whitespace."""

    if pd.isna(value):
        return pd.NA

    value = re.sub(r"\s+", " ", str(value)).strip()

    return value if value else pd.NA


def clean_tax_id(value):
    """Keep tax ID as an 8-digit string."""

    if pd.isna(value):
        return pd.NA

    value = str(value).strip()

    # Handle numeric-looking IDs, e.g. 12345.0
    if re.fullmatch(r"\d+\.0", value):
        value = value[:-2]

    if value.isdigit():
        return value.zfill(8)

    return value


# --------------------------------------------------
# 3. VALIDATE ONE SNAPSHOT
# --------------------------------------------------

def validate_snapshot(df, file_name):

    required_columns = [
        "rank",
        "tax_id",
        "company_name",
        "total_payments",
        "tax_authority_payments",
        "customs_authority_payments",
    ]

    # Required fields must not be empty
    for column in required_columns:
        if df[column].isna().any():
            raise ValueError(
                f"{file_name}: Missing values in {column}"
            )

    # Tax ID format
    valid_tax_ids = df["tax_id"].str.fullmatch(r"\d{8}")

    if not valid_tax_ids.all():
        raise ValueError(
            f"{file_name}: Invalid tax ID format"
        )

    # Duplicate tax IDs
    if df["tax_id"].duplicated().any():
        raise ValueError(
            f"{file_name}: Duplicate tax IDs found"
        )

    # Duplicate ranks
    if df["rank"].duplicated().any():
        raise ValueError(
            f"{file_name}: Duplicate ranks found"
        )

    # Ranking range
    expected_ranks = list(range(1, len(df) + 1))

    if sorted(df["rank"].tolist()) != expected_ranks:
        raise ValueError(
            f"{file_name}: Ranking is not continuous"
        )

    # Payment consistency
    calculated_total = (
        df["tax_authority_payments"]
        + df["customs_authority_payments"]
    )

    matches = np.isclose(
        df["total_payments"],
        calculated_total,
        atol=0.001,
        rtol=0
    )

    if not matches.all():
        raise ValueError(
            f"{file_name}: Total payment mismatch"
        )

    # Negative components are allowed, but reported
    negative_counts = (
        df[AMOUNT_COLUMNS].lt(0).sum()
    )

    print("\nNegative values:")
    print(negative_counts[negative_counts > 0])

    # Location is optional, report missing values
    missing_locations = df["location"].isna().sum()

    if missing_locations:
        print(
            f"WARNING: {missing_locations} missing locations"
        )

    print(f"VALIDATION PASSED: {file_name}")


# --------------------------------------------------
# 4. TRANSFORM ONE EXCEL FILE
# --------------------------------------------------

def transform_file(file_path):

    print(f"\nProcessing: {file_path.name}")

    # Period comes from parent folder
    snapshot_period = file_path.parent.name

    if not re.fullmatch(r"\d{4}_Q[1-4]", snapshot_period):
        raise ValueError(
            f"Unexpected folder name: {snapshot_period}"
        )

    # Read original Excel without assuming header structure
    raw = pd.read_excel(
        file_path,
        sheet_name=0,
        header=None,
        dtype=object
    )

    if raw.shape[1] != len(COLUMNS):
        raise ValueError(
            f"Unexpected column count in {file_path.name}: "
            f"{raw.shape[1]}"
        )

    # First 10 Excel rows are headers/metadata
    df = raw.iloc[10:].copy()

    # Remove completely empty rows only
    df = df.dropna(how="all").reset_index(drop=True)

    df.columns = COLUMNS

    # Text columns
    for column in ["company_name", "location"]:
        df[column] = df[column].apply(clean_text)

    # Tax ID must remain text
    df["tax_id"] = df["tax_id"].apply(clean_tax_id)

    # Numeric columns
    for column in ["rank"] + AMOUNT_COLUMNS:

        original = df[column]

        converted = pd.to_numeric(
            original,
            errors="coerce"
        )

        invalid = original.notna() & converted.isna()

        if invalid.any():
            raise ValueError(
                f"Invalid numeric values in {column}"
            )

        if converted.isna().any():
            raise ValueError(
                f"Missing numeric values in {column}"
            )

        df[column] = converted

    df["rank"] = df["rank"].astype(int)

    # Metadata
    df["snapshot_period"] = snapshot_period
    df["source_file"] = file_path.name
    df["source_file_hash"] = calculate_hash(file_path)
    df["extracted_at"] = datetime.now(
        timezone.utc
    ).isoformat(timespec="seconds")

    df["source_excel_row"] = range(
        11, 11 + len(df)
    )

    validate_snapshot(df, file_path.name)

    return df


# --------------------------------------------------
# 5. LOAD ALL SNAPSHOTS
# --------------------------------------------------

def main():

    files = sorted(
        RAW_DIR.rglob("*_1000.xlsx")
    )

    if not files:
        raise FileNotFoundError(
            f"No Excel files found in {RAW_DIR}"
        )

    snapshots = []

    for file_path in files:
        snapshots.append(
            transform_file(file_path)
        )

    combined = pd.concat(
        snapshots,
        ignore_index=True
    )

    # One company per snapshot
    if combined.duplicated(
        subset=["snapshot_period", "tax_id"]
    ).any():
        raise ValueError(
            "Duplicate company within a snapshot"
        )

    # Identify company name changes across snapshots
    name_variants = (
        combined.groupby("tax_id")["company_name"]
        .nunique()
    )

    changed_ids = name_variants[
        name_variants > 1
    ].index

    combined["company_name_changed"] = (
        combined["tax_id"].isin(changed_ids)
    )

    review = combined[
        combined["company_name_changed"]
    ][
        ["tax_id", "snapshot_period", "company_name"]
    ].sort_values(["tax_id", "snapshot_period"])

    # Sort final dataset
    combined = combined.sort_values(
        ["snapshot_period", "rank"]
    ).reset_index(drop=True)

    # Save processed data
    csv_path = OUTPUT_DIR / "src_top1000_cleaned.csv"
    xlsx_path = OUTPUT_DIR / "src_top1000_cleaned.xlsx"
    review_path = OUTPUT_DIR / "src_name_change_review.csv"

    combined.to_csv(
        csv_path,
        index=False,
        encoding="utf-8-sig"
    )

    combined.to_excel(
        xlsx_path,
        index=False,
        sheet_name="Cleaned_Data"
    )

    review.to_csv(
        review_path,
        index=False,
        encoding="utf-8-sig"
    )

    print("\n========== PIPELINE SUMMARY ==========")
    print(f"Files processed: {len(files)}")
    print(f"Total rows: {len(combined)}")

    print("\nRows per snapshot:")
    print(
        combined.groupby("snapshot_period")
        .size()
    )

    print(
        f"\nCompanies with name variations: "
        f"{len(changed_ids)}"
    )

    print(f"\nSaved: {csv_path}")
    print(f"Saved: {xlsx_path}")
    print(f"Saved: {review_path}")

    print("\nPIPELINE COMPLETED SUCCESSFULLY")


if __name__ == "__main__":
    main()
