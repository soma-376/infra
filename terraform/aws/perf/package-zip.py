"""Cloud Assembly가 준비한 Lambda 파일을 결정적인 ZIP으로 묶는다."""

from pathlib import Path
import stat
import sys
from zipfile import ZipFile, ZipInfo


def package(source: Path, output: Path) -> None:
    if not source.is_dir() or source.is_symlink():
        raise ValueError("Lambda asset 디렉터리가 필요하다")
    with ZipFile(output, "x") as archive:
        for entry in sorted(source.rglob("*")):
            mode = entry.lstat().st_mode
            if stat.S_ISDIR(mode):
                continue
            if not stat.S_ISREG(mode):
                raise ValueError(f"Lambda asset은 파일과 디렉터리만 허용한다: {entry.name}")
            member = ZipInfo(entry.relative_to(source).as_posix())
            member.create_system = 3
            member.external_attr = (0o100755 if mode & 0o111 else 0o100644) << 16
            archive.writestr(member, entry.read_bytes())


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]))
