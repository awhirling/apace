"""Build the native commands starting with a single Compiler C executable.

No installed tools participate. The stream reader initializes the private
process drivers before there is a command capable of running that reader.
"""
from hashlib import sha256
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from compiler.host_tools import HOST, ROOT, link_mac, require

AUTHOR = ROOT / 'apps/author'
PROCESS = ROOT / 'compiler/process'
COLLECTIONS = ROOT / 'compiler/c/collections'
VERIFY = ROOT / 'verification'
MAC = HOST == 'Darwin-arm64'
READERS = ('author', 'author-small', 'specialize', 'byte-expand', 'byte-compact',
           'byte-origin', 'project')
BASE_DRIVERS = ('author', 'read', 'diagnose', 'compile', 'project', 'select')


def configure():
    require(HOST in ('Darwin-arm64', 'Linux-x86_64'), 'Use Apple silicon or Linux x86-64.')
    os.umask(0o077)
    os.environ['LC_ALL'] = 'C'


def run(command, data):
    result = subprocess.run([command], input=data, capture_output=True)
    require(not result.returncode and result.stdout and not result.stderr,
            f'{command} failed ({result.returncode}). Diagnostic bytes: {result.stderr[:64].hex()}')
    return result.stdout


def copy_files(directory, names):
    directory.mkdir(parents=True, exist_ok=True)
    for source in names:
        shutil.copy(source, directory / source.name)


def native(data, target, host=None):
    """Link one native process object or publish an ordinary stream program."""
    if host is None and not MAC:
        target.write_bytes(data)
    else:
        obj = target.with_name(target.name + '.o')
        obj.write_bytes(data)
        if host is None:
            link_mac(target)
        elif MAC:
            subprocess.run(['xcrun', 'clang', '-arch', 'arm64', '-mmacosx-version-min=11.0',
                            '-Wl,-adhoc_codesign', obj, host, '-o', target], check=True)
            subprocess.run(['codesign', '--verify', '--strict', target], check=True)
        else:
            subprocess.run(['cc', '-no-pie', obj, host, '-o', target], check=True)
        obj.unlink()
    target.chmod(0o700)


def build_host(work):
    arch = ['xcrun', 'clang', '-arch', 'arm64', '-mmacosx-version-min=11.0'] if MAC else ['cc']
    objects = []
    for name in ('darwin.S' if MAC else 'linux.S', 'host.c'):
        obj = work / (name + '.o')
        subprocess.run([*arch, '-c', PROCESS / name, '-o', obj], check=True)
        objects.append(obj)
    ld = ['xcrun', 'ld', '-arch', 'arm64'] if MAC else ['ld']
    subprocess.run([*ld, '-r', '-o', work / 'host.o', *objects], check=True)


def source(*files):
    return b'\n'.join(path.read_bytes() for path in files) + b'\n'


class Builder:
    def __init__(self, compiler, work):
        self.work = work
        self.stream = work / 'compiler'
        compiler = Path(compiler).absolute()
        require(compiler.is_file() and os.access(compiler, os.X_OK), 'Pass a native Compiler C executable.')
        shutil.copy(compiler, self.stream)
        self.stream.chmod(0o700)
        # First build, using just the whitespace convention of the formatted
        # reader. Check it against the actual reader before proceeding.
        text = source(AUTHOR / 'author.apace')
        records = re.split(rb'(?m)^(?=\()', text)
        canonical = b''.join(b' '.join(record.split()) + b'\n' for record in records if record.strip())
        try:
            image = run(compiler, canonical)
        except SystemExit as failure:
            raise SystemExit(f'Could not compile the authoring tool. {failure}')
        require(compiler.read_bytes() == self.stream.read_bytes(), 'Compiler changed during build.')
        native(image, work / 'author')
        require(self.canon(text) == canonical, 'Author bootstrap source mismatch.')
        # Reject B even on hosts where it can build the stream reader.
        try:
            self.compile((ROOT / 'compiler/c/tests/views.apace').read_bytes())
        except SystemExit:
            raise SystemExit('This compiler cannot build the C view example. Pass a verified C2 executable.') from None
        # The small reader only receives complete requests up to 65524 bytes.
        small = re.sub(rb'(\((?:array|fill) [^ ]+ )524288(?=[ )])', rb'\g<1>65536', canonical)
        small = re.sub(rb'(\((?:array|fill) [^ ]+ )720896(?=[ )])', rb'\g<1>131072', small)
        native(self.compile(small), work / 'author-small')
        for unit in ('expand', 'compact', 'project'):
            data = self.canon(source(AUTHOR / (unit + '.apace')))
            native(self.compile(data), work / (unit if unit == 'project' else 'byte-' + unit))
            if unit == 'expand':
                origin = data.replace(b'(export run)', b'(export)').replace(
                    b'(label literal_origin) (export)', b'(label literal_origin) (export run)')
                native(self.compile(origin), work / 'byte-origin')
        c = ROOT / 'compiler/c'
        self.worker('specialize', AUTHOR / 'specialize.apace', c / 'scan.apace',
                    c / 'specialize.apace', c / 'diagnostic.apace')
        self.library = b''.join((PROCESS / name).read_bytes() for name in
                                ('import.apace', 'io.apace', 'stat.apace', 'buffers.apace'))
        (work / 'library.apace').write_bytes(self.library)
        self.process = work / 'process-compiler'
        self.build_process()
        build_host(work)

    def compile(self, data):
        return run(self.stream, data)

    def canon(self, data, initialize=False):
        # Internal definitions are private to this image. A stable ID pool
        # makes rebuilding a driver independent of host randomness.
        mode = b'i' if initialize else b'c'
        snapshot = b's' + sha256(data).hexdigest().encode()
        header = b'(' + mode + b' ' + snapshot + b' _ label use body focus index ('
        if initialize:
            header += b''.join(b'@%032x\n' % (2**127 + i) for i in range(1024))
        return run(self.work / 'author', header + b'))\n' + data + b'\0')

    def worker(self, name, *files):
        native(self.compile(self.canon(source(*files))), self.work / name)

    def build_process(self):
        from compiler.process.assemble import assemble
        program = assemble('macos' if MAC else 'linux')
        image = self.compile(program)
        expected = ('b20a0840fba783913e91b0f6fe6358374b7a7344beb11eeeba79fb5498f27569' if MAC
                    else '1e5f3beb5f9a811000ab66c8c8aa699da55b57b1a6673567908fec3d76c166bc')
        require(sha256(image).hexdigest() == expected, 'Unexpected process compiler. Rebuild C2.')
        native(image, self.process)

    def driver(self, name, path):
        draft = source(path, ROOT / 'apps/cli.draft') + self.library
        expanded = run(self.work / 'byte-expand', draft)
        canonical = self.canon(expanded, initialize=True)
        try:
            image = run(self.process, canonical)
        except SystemExit as failure:
            raise SystemExit(f'Could not build {path.relative_to(ROOT)}. {failure}') from None
        native(image, self.work / name, self.work / 'host.o')

    def author(self, full):
        for name in BASE_DRIVERS + (('tasks',) if full else ()):
            self.driver('apace-' + name, AUTHOR / ('driver.draft' if name == 'author' else name + '.draft'))
        if full:
            self.worker('check', VERIFY / 'core.apace', VERIFY / 'check.apace')
            self.worker('scalar', VERIFY / 'scalar/checker.apace')
            self.driver('apace-apx', ROOT / 'compiler/apx/driver.draft')

    def process_kit(self, out):
        lib = out / 'lib'
        self.worker('check-collections', COLLECTIONS / 'check.apace')
        self.driver('lower', COLLECTIONS / 'driver.draft')
        self.driver('apace-process', PROCESS / 'driver.draft')
        copy_files(out, [self.work / 'apace-process'])
        shutil.copy(self.stream, out / 'c')
        copy_files(lib, [self.work / x for x in (*READERS, 'lower', 'check-collections',
                                                 'host.o', 'library.apace')])
        copy_files(lib, [self.work / ('apace-' + name) for name in BASE_DRIVERS])
        copy_files(lib, [*AUTHOR.glob('*.awk'), *COLLECTIONS.glob('*.awk'),
                         AUTHOR / 'usage.txt', PROCESS / 'import.apace',
                         AUTHOR / 'expand.apace', COLLECTIONS / 'runtime.apace'])
        shutil.copy(self.process, lib / 'compiler')

    def install_author(self, root, workers):
        """Install private workers and the command tree used by the author."""
        author = root / 'apps/author'
        commands = {
            'apps/package/package': 'apps/package/driver.draft',
            'verification/adoption/adopt': 'verification/adoption/adopt.draft',
            'verification/accord/snapshots': 'verification/accord/snapshots.draft',
            'verification/scalar/check': 'verification/scalar/driver.draft',
            **{f'verification/scalar/{unit}': f'verification/scalar/{unit}.draft'
               for unit in ('batch', 'product', 'reconcile')},
        }
        outputs = {}
        for target, draft in commands.items():
            local = 'cmd-' + Path(target).name
            self.driver(local, ROOT / draft)
            outputs[root / target] = self.work / local
        for alias in ('task', 'single', 'prove', 'impact'):
            outputs[root / 'verification/scalar' / alias] = self.work / 'cmd-check'
        for name in (*READERS, 'check', 'scalar', 'compiler', 'apace-apx'):
            outputs[workers / name] = self.work / name
        for name in (*BASE_DRIVERS, 'tasks'):
            exe = self.work / ('apace-' + name)
            outputs[author / exe.name] = exe
            outputs[workers / exe.name] = exe
        for source_file in [*AUTHOR.glob('*.awk'), AUTHOR / 'usage.txt']:
            outputs[workers / source_file.name] = source_file
        if root != ROOT:
            for component in ('apps/author', 'apps/package', 'verification/scalar',
                              'verification/adoption', 'verification/accord'):
                copy_files(root / component, (ROOT / component).glob('*.awk'))
            copy_files(author, [AUTHOR / 'usage.txt'])
            copy_files(root / 'verification/scalar', [VERIFY / 'scalar/probe.apace'])
            shutil.copytree(ROOT / 'stdlib', root / 'stdlib')
        for dest, src in outputs.items():
            dest.parent.mkdir(parents=True, exist_ok=True)
            # Never overwrite a mapped executable or a symlink's destination.
            with tempfile.TemporaryDirectory(dir=dest.parent) as stage:
                item = Path(stage) / dest.name
                shutil.copy(src, item)
                item.replace(dest)


def new_directory(path, build):
    out = Path(path).absolute()
    out.mkdir()
    try:
        build(out)
    except BaseException:
        shutil.rmtree(out)
        raise
