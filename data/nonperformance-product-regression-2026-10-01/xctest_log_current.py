"""Derive serial XCTest records without mistaking suite summaries for individual tests."""
import re
import xml.etree.ElementTree as ET

def write_xunit(log_path, xml_path):
    text = log_path.read_text(errors="strict")
    starts = re.findall(r"^Test Case '-\[([^ ]+) ([^]]+)\]' started\.$", text, re.M)
    terminal = re.findall(r"^Test Case '-\[([^ ]+) ([^]]+)\]' (passed|failed|skipped) \(([0-9]+\.[0-9]+) seconds\)\.$", text, re.M)
    identities = [(c, n) for c, n, _, _ in terminal]
    assert starts and len(starts) == len(set(starts))
    assert len(identities) == len(set(identities)) and set(starts) == set(identities)
    assert starts == identities, "Serial terminal records do not follow their starts"
    totals = re.findall(r"Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?", text)
    assert totals, "Missing selected-test summary"
    tests, skipped, failures = totals[-1]
    assert int(tests) == len(terminal)
    assert int(skipped or 0) == sum(s == "skipped" for _, _, s, _ in terminal)
    assert int(failures) == sum(s == "failed" for _, _, s, _ in terminal)
    root = ET.Element("testsuites")
    suite = ET.SubElement(root, "testsuite", name="Selected serial tests", tests=tests,
                          failures=failures, skipped=str(int(skipped or 0)))
    for cls, name, state, duration in terminal:
        case = ET.SubElement(suite, "testcase", classname=cls, name=name, time=duration)
        if state == "failed": ET.SubElement(case, "failure", message="See immutable serial.log")
        if state == "skipped": ET.SubElement(case, "skipped", message="See immutable serial.log")
    expected = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    if xml_path.exists():
        assert xml_path.read_bytes() == expected, "Existing derived XML differs from immutable log"
    else:
        xml_path.write_bytes(expected)
    return {"tests": len(terminal), "passed": sum(s == "passed" for _, _, s, _ in terminal),
            "skipped": int(skipped or 0), "failures": int(failures)}
