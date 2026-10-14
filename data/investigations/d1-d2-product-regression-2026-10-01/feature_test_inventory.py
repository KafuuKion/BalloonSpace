"""Inventory these test files, including each top-level XCTestCase extension."""
import re

def feature_methods(root, files):
    identities = set()
    for relative in files:
        source = (root / relative).read_text()
        classes = set(re.findall(r"^final class (\w+)\s*:\s*XCTestCase", source, re.M))
        declarations = list(re.finditer(r"^(?:final class|extension) (\w+)\b", source, re.M))
        assert classes and declarations, relative
        file_methods = []
        for index, declaration in enumerate(declarations):
            end = declarations[index + 1].start() if index + 1 < len(declarations) else len(source)
            names = re.findall(r"func (test\w+)\s*\(", source[declaration.end():end])
            if names:
                cls = declaration.group(1)
                assert cls in classes, (relative, cls)
                file_methods.extend((cls, name) for name in names)
        assert len(file_methods) == len(re.findall(r"func (test\w+)\s*\(", source)), relative
        assert len(file_methods) == len(set(file_methods)), relative
        assert not identities & set(file_methods), relative
        identities.update(file_methods)
    return identities
