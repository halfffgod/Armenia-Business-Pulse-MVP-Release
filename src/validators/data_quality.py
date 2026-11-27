
from pathlib import Path
from datetime import datetime
import re
import unicodedata

import pandas as pd


# --------------------------------------------------
# 1. PATHS AND CONFIGURATION
# --------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parents[2]

PROCESSED_DIR = PROJECT_ROOT / "data" / "processed" / "src"

INPUT_FILE = PROCESSED_DIR / "src_top1000_cleaned.csv"
NAME_CHANGES_FILE = PROCESSED_DIR / "src_name_change_review.csv"
OUTPUT_FILE = PROCESSED_DIR / "data_quality_report.xlsx"


REQUIRED_COLUMNS = [
    "rank",
    "tax_id",
    "company_name",
    "total_payments",
    "tax_authority_payments",
    "customs_authority_payments",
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

TOLERANCE = 0.001


# --------------------------------------------------
# 2. HELPER FUNCTIONS
# --------------------------------------------------

def add_check(checks, name, status, details):
    """Add one validation result to the checks list."""

    checks.append({
        "check_name": name,
        "status": status,
        "details": details,
    })


def get_status(condition):
    """Return PASS or FAIL based on a condition."""

    return "PASS" if condition else "FAIL"


def normalize_company_name(name):
    """
    Normalize company names for comparison only.

    Removes quotation marks and normalizes whitespace.
    Original company names remain unchanged.
    """

    if pd.isna(name):
        return ""

    name = str(name)

    # Unicode normalization
    name = unicodedata.normalize("NFKC", name)

    # Remove quotation marks
    quotation_marks = "«»„“”\"'՚"

    name = name.translate(
        str.maketrans("", "", quotation_marks)
    )

    # Normalize repeated whitespace
    name = re.sub(r"\s+", " ", name)

    # Remove leading and trailing spaces
    name = name.strip()

    return name.casefold()


# --------------------------------------------------
# 3. LOAD DATA
# --------------------------------------------------

def load_data():

    if not INPUT_FILE.exists():
        raise FileNotFoundError(
            f"Input file not found: {INPUT_FILE}\n"
            "Run clean_src.py first."
        )

    # Keep tax_id as text to preserve leading zeros.
    df = pd.read_csv(
        INPUT_FILE,
        dtype={"tax_id": str}
    )

    return df


# --------------------------------------------------
# 4. VALIDATE DATA
# --------------------------------------------------

def validate_data(df):

    checks = []
    missing_values = []
    negative_values = []
    snapshot_summary = []

    # --------------------------------------------------
    # 4.1 Required columns
    # --------------------------------------------------

    missing_columns = [
        column
        for column in REQUIRED_COLUMNS
        if column not in df.columns
    ]

    if missing_columns:

        add_check(
            checks,
            "Required columns",
            "FAIL",
            f"Missing columns: {missing_columns}"
        )

        return (
            checks,
            missing_values,
            negative_values,
            snapshot_summary
        )

    add_check(
        checks,
        "Required columns",
        "PASS",
        "All required columns are present."
    )

    # --------------------------------------------------
    # 4.2 Missing values
    # --------------------------------------------------

    for column in df.columns:

        if "snapshot_period" in df.columns:

            grouped = df.groupby(
                "snapshot_period",
                dropna=False
            )

            for snapshot, group in grouped:

                missing_count = group[column].isna().sum()

                missing_values.append({
                    "snapshot_period": snapshot,
                    "column": column,
                    "missing_count": int(missing_count),
                    "missing_percentage": round(
                        missing_count / len(group) * 100, 2
                    ) if len(group) else 0,
                })

        else:

            missing_count = df[column].isna().sum()

            missing_values.append({
                "snapshot_period": "ALL",
                "column": column,
                "missing_count": int(missing_count),
                "missing_percentage": round(
                    missing_count / len(df) * 100, 2
                ) if len(df) else 0,
            })

    required_missing = {
        column: int(df[column].isna().sum())
        for column in REQUIRED_COLUMNS
    }

    has_required_missing = any(
        count > 0
        for count in required_missing.values()
    )

    add_check(
        checks,
        "Missing required values",
        "FAIL" if has_required_missing else "PASS",
        str(required_missing)
    )

    # Missing location is a warning, not a critical failure.
    if "location" in df.columns:

        missing_location = int(
            df["location"].isna().sum()
        )

        add_check(
            checks,
            "Missing locations",
            "WARNING" if missing_location > 0 else "PASS",
            f"{missing_location} rows have no location."
        )

    # --------------------------------------------------
    # 4.3 Tax ID validation
    # --------------------------------------------------

    valid_tax_ids = (
        df["tax_id"]
        .astype("string")
        .str.fullmatch(r"\d{8}", na=False)
    )

    invalid_tax_ids = int(
        (~valid_tax_ids).sum()
    )

    add_check(
        checks,
        "Tax ID format",
        get_status(invalid_tax_ids == 0),
        f"Invalid tax IDs: {invalid_tax_ids}"
    )

    # --------------------------------------------------
    # 4.4 Composite key uniqueness
    # --------------------------------------------------

    if "snapshot_period" in df.columns:

        duplicate_keys = int(
            df.duplicated(
                subset=["snapshot_period", "tax_id"]
            ).sum()
        )

        add_check(
            checks,
            "Composite key uniqueness",
            get_status(duplicate_keys == 0),
            f"Duplicate (snapshot_period, tax_id) rows: "
            f"{duplicate_keys}"
        )

    else:

        add_check(
            checks,
            "Composite key uniqueness",
            "FAIL",
            "snapshot_period column is missing."
        )

    # --------------------------------------------------
    # 4.5 Numeric validation
    # --------------------------------------------------

    existing_numeric_columns = [
        column
        for column in NUMERIC_COLUMNS
        if column in df.columns
    ]

    invalid_numeric_values = {}

    for column in existing_numeric_columns:

        original = df[column]

        converted = pd.to_numeric(
            original,
            errors="coerce"
        )

        invalid_count = int(
            (original.notna() & converted.isna()).sum()
        )

        invalid_numeric_values[column] = invalid_count

        df[column] = converted

    total_invalid_numeric = sum(
        invalid_numeric_values.values()
    )

    add_check(
        checks,
        "Numeric data types",
        get_status(total_invalid_numeric == 0),
        f"Invalid numeric values: {invalid_numeric_values}"
    )

    # --------------------------------------------------
    # 4.6 Rank validation
    # --------------------------------------------------

    if "rank" in df.columns and "snapshot_period" in df.columns:

        rank_results = []

        for snapshot, group in df.groupby("snapshot_period"):

            ranks = group["rank"].dropna()

            # Check that all ranks are valid integers.
            valid_integer_ranks = (
                ranks.mod(1).eq(0).all()
            )

            if valid_integer_ranks:

                actual_ranks = sorted(
                    ranks.astype(int).tolist()
                )

                expected_ranks = list(
                    range(1, len(group) + 1)
                )

                is_valid = (
                    len(ranks) == len(group)
                    and actual_ranks == expected_ranks
                )

            else:
                is_valid = False

            rank_results.append(is_valid)

            snapshot_summary.append({
                "snapshot_period": snapshot,
                "row_count": len(group),
                "unique_tax_ids": group["tax_id"].nunique(),
                "unique_ranks": group["rank"].nunique(),
                "min_rank": group["rank"].min(),
                "max_rank": group["rank"].max(),
                "rank_continuity": is_valid,
            })

        all_ranks_valid = (
            all(rank_results)
            if rank_results
            else False
        )

        add_check(
            checks,
            "Rank continuity",
            get_status(all_ranks_valid),
            (
                "Ranks are continuous from 1 to N "
                "within every snapshot."
                if all_ranks_valid
                else "One or more snapshots have invalid ranks."
            )
        )

    # --------------------------------------------------
    # 4.7 Payment formula validation
    # --------------------------------------------------

    payment_columns = [
        "total_payments",
        "tax_authority_payments",
        "customs_authority_payments",
    ]

    payment_columns_exist = all(
        column in df.columns
        for column in payment_columns
    )

    if payment_columns_exist:

        calculated_total = (
            df["tax_authority_payments"]
            + df["customs_authority_payments"]
        )

        difference = (
            df["total_payments"] - calculated_total
        ).abs()

        valid_rows = (
            df["total_payments"].notna()
            & calculated_total.notna()
        )

        formula_errors = int(
            (difference[valid_rows] > TOLERANCE).sum()
        )

        add_check(
            checks,
            "Total payments formula",
            get_status(
                formula_errors == 0
                and valid_rows.all()
            ),
            (
                f"Rows with formula mismatch: {formula_errors}. "
                f"Tolerance: {TOLERANCE}"
            )
        )

    # --------------------------------------------------
    # 4.8 Negative values
    # --------------------------------------------------

    for column in existing_numeric_columns:

        negative_count = int(
            (df[column] < 0).sum()
        )

        negative_values.append({
            "column": column,
            "negative_count": negative_count,
        })

    total_negative = sum(
        item["negative_count"]
        for item in negative_values
    )

    add_check(
        checks,
        "Negative numeric values",
        "WARNING" if total_negative > 0 else "PASS",
        (
            f"Total negative values across numeric columns: "
            f"{total_negative}. These values are preserved."
        )
    )

    return (
        checks,
        missing_values,
        negative_values,
        snapshot_summary
    )


# --------------------------------------------------
# 5. LOAD AND FILTER COMPANY NAME REVIEW
# --------------------------------------------------

def load_name_changes():

    expected_columns = [
        "tax_id",
        "snapshot_period",
        "company_name",
    ]

    if not NAME_CHANGES_FILE.exists():

        return pd.DataFrame(
            columns=expected_columns
        )

    name_changes = pd.read_csv(
        NAME_CHANGES_FILE,
        dtype={"tax_id": str}
    )

    if name_changes.empty:
        return pd.DataFrame(
            columns=expected_columns
        )

    missing_columns = [
        column
        for column in expected_columns
        if column not in name_changes.columns
    ]

    if missing_columns:
        raise ValueError(
            "Name changes file is missing columns: "
            f"{missing_columns}"
        )

    # Normalize names for comparison.
    # Original company names remain unchanged.

    name_changes["normalized_name"] = (
        name_changes["company_name"]
        .apply(normalize_company_name)
    )

    # Count distinct normalized names per tax ID.
    name_change_counts = (
        name_changes.groupby("tax_id")["normalized_name"]
        .nunique()
    )

    # Keep only companies with actual name differences.
    actual_changes = name_change_counts[
        name_change_counts > 1
    ].index

    name_changes = name_changes[
        name_changes["tax_id"].isin(actual_changes)
    ].copy()

    # Remove temporary comparison column.
    name_changes.drop(
        columns=["normalized_name"],
        inplace=True
    )

    return (
        name_changes
        .sort_values(["tax_id", "snapshot_period"])
        .reset_index(drop=True)
    )


# --------------------------------------------------
# 6. GENERATE EXCEL REPORT
# --------------------------------------------------

def generate_report(
    checks,
    missing_values,
    negative_values,
    snapshot_summary,
    name_changes
):

    checks_df = pd.DataFrame(checks)

    missing_df = pd.DataFrame(missing_values)

    negative_df = pd.DataFrame(negative_values)

    snapshot_df = pd.DataFrame(snapshot_summary)

    # --------------------------------------------------
    # 6.1 Company name variations
    # --------------------------------------------------

    name_changes_rows = len(name_changes)

    name_changes_companies = (
        name_changes["tax_id"].nunique()
        if not name_changes.empty
        else 0
    )

    checks_df = pd.concat(
        [
            checks_df,
            pd.DataFrame([{
                "check_name": "Company name variations",
                "status": (
                    "WARNING"
                    if name_changes_companies > 0
                    else "PASS"
                ),
                "details": (
                    f"{name_changes_companies} companies "
                    f"with actual name variations; "
                    f"{name_changes_rows} rows require review."
                ),
            }])
        ],
        ignore_index=True
    )

    # --------------------------------------------------
    # 6.2 Overall status
    # --------------------------------------------------

    if (checks_df["status"] == "FAIL").any():

        overall_status = "FAIL"

    elif (checks_df["status"] == "WARNING").any():

        overall_status = "WARNING"

    else:

        overall_status = "PASS"

    # --------------------------------------------------
    # 6.3 Overview
    # --------------------------------------------------

    overview_df = pd.DataFrame([{
        "report_generated_at": datetime.now().strftime(
            "%Y-%m-%d %H:%M:%S"
        ),
        "overall_status": overall_status,
        "total_checks": len(checks_df),
        "passed_checks": int(
            (checks_df["status"] == "PASS").sum()
        ),
        "warnings": int(
            (checks_df["status"] == "WARNING").sum()
        ),
        "failed_checks": int(
            (checks_df["status"] == "FAIL").sum()
        ),
    }])

    # --------------------------------------------------
    # 6.4 Write Excel report
    # --------------------------------------------------

    with pd.ExcelWriter(
        OUTPUT_FILE,
        engine="openpyxl"
    ) as writer:

        overview_df.to_excel(
            writer,
            sheet_name="Overview",
            index=False
        )

        checks_df.to_excel(
            writer,
            sheet_name="Validation_Checks",
            index=False
        )

        snapshot_df.to_excel(
            writer,
            sheet_name="Snapshot_Summary",
            index=False
        )

        missing_df.to_excel(
            writer,
            sheet_name="Missing_Values",
            index=False
        )

        negative_df.to_excel(
            writer,
            sheet_name="Negative_Values",
            index=False
        )

        name_changes.to_excel(
            writer,
            sheet_name="Name_Changes",
            index=False
        )

    print("\n========== DATA QUALITY REPORT ==========")

    print(f"Overall status: {overall_status}")

    print(
        f"PASS: {(checks_df['status'] == 'PASS').sum()}"
    )

    print(
        f"WARNING: {(checks_df['status'] == 'WARNING').sum()}"
    )

    print(
        f"FAIL: {(checks_df['status'] == 'FAIL').sum()}"
    )

    print(
        f"Companies with actual name variations: "
        f"{name_changes_companies}"
    )

    print(
        f"Rows requiring name review: "
        f"{name_changes_rows}"
    )

    print(f"\nReport location: {OUTPUT_FILE}")


# --------------------------------------------------
# 7. MAIN
# --------------------------------------------------

def main():

    print("Starting data quality validation...")

    df = load_data()

    print(f"Loaded {len(df)} rows.")

    (
        checks,
        missing_values,
        negative_values,
        snapshot_summary
    ) = validate_data(df)

    name_changes = load_name_changes()

    generate_report(
        checks,
        missing_values,
        negative_values,
        snapshot_summary,
        name_changes
    )

    print("\nValidation completed.")


if __name__ == "__main__":
    main()
