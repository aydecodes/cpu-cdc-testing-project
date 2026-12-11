
import numpy as np
import os
import sys

# --------------------------------------------------
# Configuration
# --------------------------------------------------

WIDTH = 640
HEIGHT = 480

OUTPUT_WIDTH = WIDTH - 2
OUTPUT_HEIGHT = HEIGHT - 2
OUTPUT_SIZE = OUTPUT_WIDTH * OUTPUT_HEIGHT

EXPECTED_FILE = "expected_output.npy"
ACTUAL_FILE = "actual_output.bin"

# Allow small differences if needed.
TOLERANCE = 0

# --------------------------------------------------
# Load expected Python reference
# --------------------------------------------------

def load_expected():
    if not os.path.exists(EXPECTED_FILE):
        raise FileNotFoundError(
            f"Missing reference file: {EXPECTED_FILE}. "
            "Run sobel_reference.py first."
        )

    expected = np.load(EXPECTED_FILE)

    if expected.shape != (OUTPUT_HEIGHT, OUTPUT_WIDTH):
        raise ValueError(
            f"Unexpected reference dimensions: {expected.shape}"
        )

    return expected.astype(np.uint8)


# --------------------------------------------------
# Load actual FPGA output
# --------------------------------------------------

def load_actual():
    if not os.path.exists(ACTUAL_FILE):
        raise FileNotFoundError(
            f"Missing FPGA output file: {ACTUAL_FILE}. "
            "Export the output buffer from your C application first."
        )

    if ACTUAL_FILE.endswith(".npy"):
        actual = np.load(ACTUAL_FILE)

        if actual.shape != (OUTPUT_HEIGHT, OUTPUT_WIDTH):
            raise ValueError(
                f"Unexpected FPGA output dimensions: {actual.shape}"
            )

        return actual.astype(np.uint8)

    if ACTUAL_FILE.endswith(".bin"):
        raw = np.fromfile(ACTUAL_FILE, dtype=np.uint8)

        if raw.size != OUTPUT_SIZE:
            raise ValueError(
                f"Expected {OUTPUT_SIZE} bytes, received {raw.size}."
            )

        return raw.reshape(OUTPUT_HEIGHT, OUTPUT_WIDTH)

    raise ValueError("Unsupported FPGA output format.")


# --------------------------------------------------
# Compare outputs
# --------------------------------------------------

def compare(expected, actual):

    difference = np.abs(
        expected.astype(np.int16) -
        actual.astype(np.int16)
    )

    mismatches = difference > TOLERANCE

    mismatch_count = np.count_nonzero(mismatches)
    total_pixels = expected.size

    mae = np.mean(difference)
    max_error = np.max(difference)

    accuracy = (
        100.0 * (total_pixels - mismatch_count) / total_pixels
    )

    print("\n========== SOBEL COMPARISON ==========")

    print(f"Image dimensions : {WIDTH} x {HEIGHT}")
    print(f"Output dimensions: {OUTPUT_WIDTH} x {OUTPUT_HEIGHT}")
    print(f"Total pixels     : {total_pixels}")
    print(f"Matching pixels  : {total_pixels - mismatch_count}")
    print(f"Mismatched pixels: {mismatch_count}")
    print(f"Pixel agreement  : {accuracy:.4f}%")
    print(f"Mean absolute error: {mae:.4f}")
    print(f"Maximum error      : {max_error}")

    print("\nFirst 10 mismatches:")

    locations = np.argwhere(mismatches)

    for y, x in locations[:10]:
        print(
            f"({y}, {x}) | "
            f"Expected: {expected[y, x]} | "
            f"FPGA: {actual[y, x]} | "
            f"Error: {difference[y, x]}"
        )

    if mismatch_count == 0:
        print("\nPASS: FPGA output matches Python reference.")
    else:
        print("\nFAIL: FPGA output differs from Python reference.")

    print("======================================\n")

    # Save a difference image for debugging
    np.save("difference.npy", difference.astype(np.uint16))

    return mismatch_count == 0


# --------------------------------------------------
# Main
# --------------------------------------------------

def main():

    try:
        expected = load_expected()
        actual = load_actual()

        success = compare(expected, actual)

        sys.exit(0 if success else 1)

    except Exception as error:
        print(f"\nERROR: {error}")
        sys.exit(2)


if __name__ == "__main__":
    main()
