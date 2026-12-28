"""Reads the result of the official registry tests. A green result alone is not enough: this also
fails when fewer tests ran than expected, or when one was skipped that is not listed here."""
import sys
import xml.etree.ElementTree as ET

SUITE = "OCI Distribution Conformance Tests "
EXPECTED_RUNS = 65
MAY_SKIP = {
    # Tinctura never shares a layer unless the sender names where it comes from. The test for that runs.
    "Push Cross-Repository Blob Mount Cross-mounting without from, and automatic content discovery enabled should return a 201",
    # The other half of an either-or. Tinctura shares the layer at once, and the test for that runs.
    "Push Cross-Repository Blob Mount Cross-mounting of nonexistent blob should yield session id",
    # Only for registries that already hold test images. The tests push their own.
    "Pull Setup Get tag name from environment",
    "Content Discovery Setup Populate registry with test tags (no push)",
}
# Tinctura does not delete through this interface.
MAY_SKIP_CATEGORY = "Content Management "

ran, skipped, faults = [], [], []
for case in ET.parse(sys.argv[1]).iter("testcase"):
    if not case.get("name").startswith(SUITE):
        continue
    name = case.get("name").removeprefix(SUITE)
    if case.find("skipped") is not None:
        skipped.append(name)
        if name not in MAY_SKIP and not name.startswith(MAY_SKIP_CATEGORY):
            faults.append(f"skipped: {name}")
        continue
    ran.append(name)
    if case.find("failure") is not None or case.find("error") is not None:
        faults.append(f"failed: {name}")
if len(ran) < EXPECTED_RUNS:
    faults.append(f"only {len(ran)} tests ran, expected {EXPECTED_RUNS}")

for category in ("Pull", "Push", "Content Discovery", "Content Management"):
    print(f"{category}: {sum(n.startswith(category + ' ') for n in ran)} ran, {sum(n.startswith(category + ' ') for n in skipped)} skipped")
for name in skipped:
    if not name.startswith(MAY_SKIP_CATEGORY):
        print(f"skipped as expected: {name}" if name in MAY_SKIP else f"skipped: {name}")
for fault in faults:
    print(f"FAILED: {fault}", file=sys.stderr)
print(f"{len(ran)} official tests ran, {len(faults)} faults")
sys.exit(1 if faults else 0)
