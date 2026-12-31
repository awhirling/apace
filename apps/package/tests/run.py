#!/usr/bin/env python3
"""Exercise local pins, imports, specializations and ELF field reads."""

from pathlib import Path
import re
import shutil
import sys
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "author/tests"))
from support import AuthorTest, ROOT

EXAMPLE = ROOT / "apps/package/example"
BOUNDS = ROOT / "stdlib/std_bounds"
LIBRARIES = ("+std_binary", "+std_bounds", "+std_sequence")


class Packages(AuthorTest):
    def pack(self, *args):
        return self.author("package", *args, *LIBRARIES)

    def prove_instances(self, program, label, count):
        ids = [row.split()[1] for row in program.read_text().splitlines() if f"(label {label})" in row]
        self.assertEqual(len(ids), count)
        for target in ids:
            self.author("prove", program, target)

    def test_package_and_read(self):
        self.assertEqual(self.pack("--lock", EXAMPLE), (EXAMPLE / "apace.lock").read_text())
        program = self.save("program", self.pack(EXAMPLE))
        self.assertEqual(program.read_text(), self.author("package", EXAMPLE, *reversed(LIBRARIES)))
        demo = self.work / "demo"
        self.author("build", program, demo)
        for expected, data in enumerate([b"\0abc", b"a\0b\0", b"ab\0c", b"123\0", b"1234"]):
            self.assertEqual(self.invoke(demo, data=data).stdout, expected.to_bytes(4, "little"))
        self.assertEqual(self.invoke(demo, data=b"ab", status=1).stdout, b"")
        for name in ("range_fits", "read_u32_le", "encode_u32_le", "locate_zero"):
            self.author("prove", program, name)
        # The second specialization is checked even without a u32 call in the root.
        self.prove_instances(program, "find_first", 2)

    def test_elf(self):
        elf = self.save("elf", self.author("package", "apps/package/elf", "+std_binary", "+std_bounds"))
        self.author("prove", elf, "read_u16_le")
        self.author("prove", elf, "read_machine")

        # Using capacity instead of the received byte count must break the contract.
        padded = self.save("padded", elf.read_text().replace("(call fits used pos (u32 2))",
                                                             "(call fits (len src) pos (u32 2))"))
        verdict = self.author("prove", padded, "read_u16_le", "--json", status=1)
        self.assertIn('"status":"refuted"', verdict)
        machine = self.work / "machine"
        self.author("build", elf, machine)
        fields = (ROOT / "bootstrap/seed/0/expander.elf").read_bytes()[16:20]
        for data, result in [(fields, 62), (b"\x02\0\x34\xfe", 0xfe34), (b"\x02\0\0\0", 0)]:
            self.assertEqual(self.invoke(machine, data=data).stdout, result.to_bytes(4, "little"))
        for short in (b"", b"a", b"ab", b"abc"):
            self.assertEqual(self.invoke(machine, data=short, status=1).stdout, b"")

    def test_word_specialization(self):
        client = shutil.copytree(EXAMPLE, self.work / "client")
        main = client / "main.apace"
        word = main.read_text().replace("dbc76 u8", "dbc76 u32").replace(
            "(call locate (call encode word) 0)", "(call locate (put (fill u32 4 word) 3 (u32 0)) (u32 0))")
        main.write_text(word)
        program = self.save("other", self.pack(client))
        binary = self.work / "word"
        self.author("build", program, binary)
        self.assertEqual(self.invoke(binary, data=b"abc\0").stdout, b"\x03\0\0\0")
        self.assertEqual(self.invoke(binary, data=bytes(4)).stdout, bytes(4))

    def test_pins(self):
        self.reject("Missing dependency", "package", EXAMPLE, "+std_binary", "+std_sequence")
        self.reject("Duplicate package", "package", EXAMPLE, *LIBRARIES, "+std_sequence")
        bounds = shutil.copytree(BOUNDS, self.work / "bounds")
        source = bounds / "bounds.apace"
        original = source.read_text()
        source.write_text(original + "\n")
        self.assertEqual(self.author("package", EXAMPLE, bounds, "+std_binary", "+std_sequence"),
                         self.pack(EXAMPLE))
        args = (EXAMPLE, "+std_binary", bounds, "+std_sequence")
        source.write_text(original.replace("label range_fits", "label other"))
        self.reject("differ from apace.lock", "package", *args)
        version = bounds / "apace.version"
        version.write_text("(2 0 0)\n")
        self.reject("Version outside", "package", "--lock", EXAMPLE, "+std_sequence", "+std_binary", bounds)
        version.write_text("(1 0 0)\n")
        source.write_text(original.replace("(export range_fits)", "(export)"))
        self.reject("Private dependency", "package", "--lock", *args)
        need = "(need @8c8ee6a5b01942f69dda58b1f6462a21 (1 0 0) (2 0 0) (imports @a146009d1144448185d3a3f06c93bd7c))"
        manifest = bounds / "apace.pkg"
        manifest.write_text(manifest.read_text().replace("(requires)", f"(requires {need})"))
        self.reject("Cyclic package requirements", "package", "--lock", *args)

    def test_imports(self):
        client = shutil.copytree(EXAMPLE, self.work / "client")
        args = ("package", "--lock", client, *LIBRARIES)
        manifest = client / "apace.pkg"
        manifest.write_text(manifest.read_text().replace(" @a5afc2a160ce49e7bb1e92208ee3b6c7", ""))
        self.reject("Missing direct import", *args)
        shutil.copyfile(EXAMPLE / "apace.pkg", manifest)
        main = client / "main.apace"
        original = main.read_text()
        main.write_text(original.replace("dbc76 u8", "dbc76 u8 u32"))
        self.reject("Wrong type arguments", *args)
        main.write_text(re.sub(r"\(of (@[0-9a-f]*) u8\)", r"\1", original))
        self.reject("Missing type arguments", *args)

    def test_source_bytes_and_file_kinds(self):
        client = shutil.copytree(EXAMPLE, self.work / "client with spaces")
        self.assertEqual(self.pack(client), self.pack(EXAMPLE))
        source = client / "main.apace"
        source.write_bytes(source.read_bytes() + b"\x00")
        self.reject("unquoted Apace forms", "package", client, *LIBRARIES)
        source.unlink()
        source.symlink_to(EXAMPLE / "main.apace")
        self.reject("Expected a regular", "package", client, *LIBRARIES)
        source.unlink()
        source.mkdir()
        self.reject("Expected a regular", "package", client, *LIBRARIES)

    def test_generic_record_forwarding(self):
        # A generic function forwards two parameters even when their types differ.
        client = shutil.copytree(EXAMPLE, self.work / "client")
        record = "@34b5540c625c42f8b7ce3857936b8d7f"
        reader = "@397d8bd4e7a04867aa81f84aa48b1987"
        manifest = client / "apace.pkg"
        manifest.write_text(manifest.read_text().replace("(members ", f"(members {record} {reader} "))
        source = client / "records.apace"
        source.write_text(f"""(apace 0)
(type {record} (label row) (shape (params t u) (record (key (param t)) (data (param u)))))
(fn {reader} (label row_key) (export)
  (contract (params t u)
    (in (row (of {record} (param t) (param u)))) (out (param t))
    (require true) (ensure (eq result (field row key))))
  (body (field row key)))
""")
        rows = self.save("rows", self.pack(client))
        self.assertEqual(rows.read_text().count("(label row)"), 4)
        self.prove_instances(rows, "row_key", 4)
        source.write_text(source.read_text().replace("(body (field row key))", "(body (let r row (field r key)))"))
        refactor = self.save("refactor", self.pack(client))
        self.assertIn("4 established, 0 refuted, 0 unknown", self.author("impact", rows, refactor))
        source.write_text(source.read_text().replace("(param u)", "(param missing)"))
        self.reject("Free type parameter", "package", "--lock", client, *LIBRARIES)


if __name__ == "__main__":
    unittest.main()
