"""Increase only the two capacity limits that keep Linux B2 from compiling C."""

from host_tools import ROOT, compare, compile_image, copy_b2, note, verify_digest


def build_bridge(source, work):
    note('Rebuilding the larger bootstrap compiler with B2')
    b2 = copy_b2(source, work)
    lines = (ROOT / 'compiler/b.apace').read_bytes().splitlines(keepends=True)
    for index, line in enumerate(lines):
        if b'(label array_words) ' in line:
            # This byte count is a limit. The identical number in the ELF
            # adapter is an address and must stay unchanged.
            line = line.replace(b'(u32 268435456)', b'(u32 469762048)')
        elif b'(label compile) ' not in line:
            continue
        lines[index] = line.replace(b'(u32 67108864)', b'(u32 117440512)').replace(
            b'(u32 67108865)', b'(u32 117440513)')
    program = work / 'bridge.apace'
    program.write_bytes(b''.join(lines))
    verify_digest(program, '8bf2f5affdcc778b73e9fcae15f8fcfdf135d63e69029a11f2f7a031de6d4963')
    bridge = work / 'bridge'
    compile_image(b2, program, bridge)
    verify_digest(bridge, 'f82b4e5c6be1fa602bd939fe288b9eaa862fa210e6b7f134d0d59a58aecab112')
    bridge.chmod(0o700)
    compile_image(bridge, program, work / 'rebuilt')
    compare(bridge, work / 'rebuilt')
    (work / 'rebuilt').unlink()
    return bridge
