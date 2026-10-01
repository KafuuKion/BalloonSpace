"""Verify native XCTest case completion; serial SwiftPM did not emit an XML file."""
import re
import xml.etree.ElementTree as ET


def read_results(directory):
    xml = directory / "tests.xml"
    if xml.exists():
        cases = list(ET.parse(xml).iter("testcase"))
        def names(tag=None):
            return [f"{c.attrib['classname'].split('.')[-1]}/{c.attrib['name']}" for c in cases
                    if tag is None or c.find(tag) is not None]
        return {"report_source": "swiftpm-xunit", "executed": len(cases), "methods": names(),
                "failed_methods": names("failure"), "errors": names("error"), "skipped": names("skipped")}
    log = (directory / "tests.log").read_text()
    started = re.findall(r"Test Case '-\[\w+\.(\w+) (\w+)\]' started\.", log)
    completed = re.findall(r"Test Case '-\[\w+\.(\w+) (\w+)\]' (passed|failed|skipped) \(([0-9.]+) seconds\)\.", log)
    assert started and len(started) == len(completed), "Every started case must finish."
    assert len(set(started)) == len(started), "Duplicate XCTest case execution."
    assert set(started) == {(c, m) for c, m, _, _ in completed}
    suite = re.search(r"Test Suite 'Selected tests' (passed|failed).*?Executed (\d+) tests?, with (\d+) failures? \((\d+) unexpected\)", log, re.S)
    assert suite and int(suite[2]) == len(completed), "Require the final selected XCTest suite result."
    assert int(suite[4]) == 0, "Unexpected XCTest failures are not a controlled result."
    failures = [f"{c}/{m}" for c, m, state, _ in completed if state == "failed"]
    assert (suite[1] == "failed") == bool(failures)
    return {"report_source": "native-xctest-log", "executed": len(completed),
            "methods": [f"{c}/{m}" for c, m, _, _ in completed], "failed_methods": failures,
            "errors": [], "skipped": [f"{c}/{m}" for c, m, state, _ in completed if state == "skipped"],
            "assertion_failures": int(suite[3])}
