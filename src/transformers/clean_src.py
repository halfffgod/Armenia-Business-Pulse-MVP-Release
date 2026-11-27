
import hashlib
import re
import unicodedata
from datetime import datetime
from pathlib import Path

import pandas as pd


# --------------------------------------------------
# PATHS AND CONFIGURATION
# --------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parents[2]

RAW_DIR = PROJECT_ROOT / "data" / "raw" / "src"
OUTPUT_DIR = PROJECT_ROOT / "data" / "processed" / "src"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


# --------------------------------------------------
# COLUMN MAPPING
# --------------------------------------------------

COLUMN_NAMES = [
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

TEXT_COLUMNS = [
    "tax_id",
    "company_name",
    "location",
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
]

REQUIRED_COLUMNS = [
    "rank",
    "tax_id",
    "company_name",
    "total_payments",
    "tax_authority_payments",
    "customs_authority_payments",
]


# --------------------------------------------------
# HELPER FUNCTIONS
# --------------------------------------------------

def calculate_file_hash(file_path):
    """Calculate SHA-256 hash of a source file."""

    sha256 = hashlib.sha256()

    with open(file_path, "rb") as file:
        for chunk in iter(lambda: file.read(8192), b""):
            sha256.update(chunk)

    return sha256.hexdigest()


def clean_text(value):
    """Clean text values without changing their meaning."""

    if pd.isna(value):
        return None

    value = str(value)
    value = re.sub(r"\s+", " ", value)
    value = value.strip()

    return value if value else None


def normalize_company_name(name):
    """
    Normalize company names for comparison only.

    Removes quotation marks and normalizes whitespace.
    Original company names remain unchanged.
    """

    if pd.isna(name):
        return ""

    name = str(name)

    name = unicodedata.normalize("NFKC", name)

    quotation_marks = "«»„“”\"'՚"

    name = name.translate(
        str.maketrans("", "", quotation_marks)
    )

    name = re.sub(r"\s+", " ", name)

    name = name.strip()

    return name.casefold()


def clean_numeric(value):
    """Convert numeric values to numbers."""

    if pd.isna(value):
        return None

    if isinstance(value, str):
        value = value.replace(",", "").replace(" ", "").strip()

        if value == "":
            return None

    return pd.to_numeric(value, errors="coerce")


def extract_snapshot_period(file_path):
    """Extract snapshot period from its parent folder name."""

    return file_path.parent.name


def read_src_file(file_path):
    """
    Read an SRC Excel file.

    The first 10 rows contain report metadata.
    Actual column headers are located in row 11.
    """

    df = pd.read_excel(
        file_path,
        header=None,
        skiprows=10,
        dtype=object,
    )

    if df.empty:
        raise ValueError(
            f"No data found in source file: {file_path.name}"
        )

    if df.shape[1] != len(COLUMN_NAMES):
        raise ValueError(
            f"Unexpected number of columns in {file_path.name}. "
            f"Expected {len(COLUMN_NAMES)}, "
            f"found {df.shape[1]}."
        )

    df.columns = COLUMN_NAMES

    # Excel row number of the original source record.
    # Data starts at Excel row 11.
    df["source_excel_row"] = range(11, 11 + len(df))

    # Remove completely empty rows.
    df = df.dropna(
        subset=["rank", "tax_id", "company_name"],
        how="all",
    ).copy()

    return df


def transform_src_file(file_path):
    """Clean and standardize one SRC snapshot."""

    print(f"Processing: {file_path.name}")

    df = read_src_file(file_path)

    # Clean text columns.
    for column in TEXT_COLUMNS:
        df[column] = df[column].apply(clean_text)

    # Keep tax IDs as strings and preserve leading zeros.
    df["tax_id"] = (
        df["tax_id"]
        .astype("string")
        .str.replace(r"\.0$", "", regex=True)
        .str.strip()
        .str.zfill(8)
    )

    # Convert numeric columns.
    for column in NUMERIC_COLUMNS:
        df[column] = df[column].apply(clean_numeric)

    # Add source metadata.
    df["snapshot_period"] = extract_snapshot_period(file_path)

    df["source_file"] = file_path.name

    df["source_file_hash"] = calculate_file_hash(file_path)

    df["extracted_at"] = datetime.now().isoformat(
        timespec="seconds"
    )

    # Keep only rows with an actual taxpayer identifier.
    df = df[
        df["tax_id"].notna()
        & df["tax_id"].ne("")
    ].copy()

    return df


# --------------------------------------------------
# DATA VALIDATION
# --------------------------------------------------

def validate_snapshot(df, file_name):
    """Run basic validation checks on one snapshot."""

    print(f"\nValidation: {file_name}")

    errors = []

    # Required columns.
    missing_columns = [
        column
        for column in REQUIRED_COLUMNS
        if column not in df.columns
    ]

    if missing_columns:
        errors.append(
            f"Missing required columns: {missing_columns}"
        )

    # Missing required values.
    for column in REQUIRED_COLUMNS:
        if column in df.columns:
            missing_count = df[column].isna().sum()

            if missing_count > 0:
                errors.append(
                    f"{column}: {missing_count} missing values"
                )

    # Tax ID format.
    invalid_tax_ids = ~df["tax_id"].astype(str).str.fullmatch(
        r"\d{8}"
    )

    if invalid_tax_ids.any():
        errors.append(
            f"Invalid tax IDs: {invalid_tax_ids.sum()}"
        )

    # Duplicate tax IDs within a snapshot.
    duplicate_tax_ids = df["tax_id"].duplicated().sum()

    if duplicate_tax_ids > 0:
        errors.append(
            f"Duplicate tax IDs: {duplicate_tax_ids}"
        )

    # Rank validation.
    ranks = df["rank"].dropna()

    if ranks.empty:
        errors.append("No valid ranks found.")

    elif (
        not ranks.eq(ranks.astype(int)).all()
        or sorted(ranks.astype(int).tolist())
        != list(range(1, len(ranks) + 1))
    ):
        errors.append(
            "Ranks are not continuous from 1 to N."
        )

    # Total payments formula.
    expected_total = (
        df["tax_authority_payments"]
        + df["customs_authority_payments"]
    )

    formula_errors = (
        df["total_payments"] - expected_total
    ).abs() > 0.001

    if formula_errors.fillna(True).any():
        errors.append(
            f"Total payments formula mismatches: "
            f"{formula_errors.fillna(True).sum()}"
        )

    # Report results.
    if errors:
        print("VALIDATION FAILED:")

        for error in errors:
            print(f"  - {error}")

        raise ValueError(
            f"Validation failed for {file_name}"
        )

    print("Validation passed.")


# --------------------------------------------------
# COMPANY NAME CHANGE DETECTION
# --------------------------------------------------

def detect_company_name_changes(combined):
    """
    Detect actual company name variations across snapshots.

    Formatting-only differences such as quotation marks
    and whitespace are ignored.
    """

    combined["company_name_normalized"] = (
        combined["company_name"]
        .apply(normalize_company_name)
    )

    name_change_counts = (
        combined.groupby("tax_id")["company_name_normalized"]
        .nunique()
    )

    changed_tax_ids = name_change_counts[
        name_change_counts > 1
    ].index

    combined["company_name_changed"] = (
        combined["tax_id"].isin(changed_tax_ids)
    )

    name_changes = combined.loc[
        combined["company_name_changed"],
        [
            "tax_id",
            "snapshot_period",
            "company_name",
        ],
    ].copy()

    name_changes = name_changes.sort_values(
        ["tax_id", "snapshot_period"]
    )

    name_changes.to_csv(
        OUTPUT_DIR / "src_name_change_review.csv",
        index=False,
        encoding="utf-8-sig",
    )

    # Remove helper column from the final dataset.
    combined.drop(
        columns=["company_name_normalized"],
        inplace=True,
    )

    print(
        f"Companies with name variations: "
        f"{len(changed_tax_ids)}"
    )

    print(
        f"Rows requiring name review: "
        f"{len(name_changes)}"
    )

    return combined


# --------------------------------------------------
# MAIN PIPELINE
# --------------------------------------------------

def main():

    print("=" * 60)
    print("SRC TOP 1000 DATA TRANSFORMATION")
    print("=" * 60)

    # Find all source Excel files.
    source_files = sorted(
        RAW_DIR.glob("*/*_1000.xlsx")
    )

    if not source_files:
        raise FileNotFoundError(
            f"No source Excel files found in {RAW_DIR}"
        )

    print(f"\nFound {len(source_files)} source files.")

    transformed_snapshots = []

    # Process each snapshot.
    for file_path in source_files:

        df = transform_src_file(file_path)

        validate_snapshot(
            df,
            file_path.name,
        )

        transformed_snapshots.append(df)

    # Combine snapshots.
    combined = pd.concat(
        transformed_snapshots,
        ignore_index=True,
    )

    # Detect company name variations.
    combined = detect_company_name_changes(
        combined
    )

    # Final column order.
    final_columns = [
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

    combined = combined[final_columns]

    # Save CSV for Python, SQL and DuckDB.
    csv_path = OUTPUT_DIR / "src_top1000_cleaned.csv"

    combined.to_csv(
        csv_path,
        index=False,
        encoding="utf-8-sig",
    )

    # Save XLSX for manual inspection.
    xlsx_path = OUTPUT_DIR / "src_top1000_cleaned.xlsx"

    combined.to_excel(
        xlsx_path,
        index=False,
    )

    print("\n" + "=" * 60)
    print("TRANSFORMATION COMPLETED")
    print("=" * 60)

    print(f"Total rows: {len(combined)}")

    print(
        f"Snapshots: "
        f"{combined['snapshot_period'].nunique()}"
    )

    print(f"\nCSV saved: {csv_path}")

    print(f"Excel saved: {xlsx_path}")

    print(
        f"Name review saved: "
        f"{OUTPUT_DIR / 'src_name_change_review.csv'}"
    )


if __name__ == "__main__":
    main()
