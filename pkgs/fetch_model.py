import argparse
import fcntl
import hashlib
import json
from pathlib import Path
import subprocess
import sys


def verify(path, item):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"{path}: not a regular file")
    if path.stat().st_size != item["size"]:
        raise ValueError(f"{path}: unexpected file size")
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if digest != item["sha256"]:
        raise ValueError(f"{path}: SHA-256 mismatch")


def fetch(directory, manifest):
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".fetch.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for item in manifest["files"]:
            name = Path(item["path"]).name
            target = directory / name
            if target.exists() or target.is_symlink():
                verify(target, item)
                continue
            partial = directory / f"{name}.part"
            if partial.is_symlink() or (partial.exists() and not partial.is_file()):
                raise ValueError(f"{partial}: not a regular file")
            if not partial.exists() or partial.stat().st_size < item["size"]:
                url = (
                    f"https://huggingface.co/{manifest['repo']}/resolve/"
                    f"{manifest['revision']}/{item['path']}"
                )
                subprocess.run(
                    [
                        "curl", "--fail", "--location", "--proto", "=https",
                        "--proto-redir", "=https", "--retry", "3",
                        "--connect-timeout", "20", "--continue-at", "-",
                        "--output", str(partial), url,
                    ],
                    check=True,
                )
            verify(partial, item)
            target.hardlink_to(partial)
            partial.unlink()


def main():
    parser = argparse.ArgumentParser(description="Fetch and verify the pinned Qwen4 GGUF shards")
    parser.add_argument("manifest", type=Path)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    try:
        manifest = json.loads(args.manifest.read_text())
        if args.verify_only:
            for item in manifest["files"]:
                verify(args.directory / Path(item["path"]).name, item)
        else:
            fetch(args.directory, manifest)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        return 1
    print(f"Verified {len(manifest['files'])} GGUF shard(s) in {args.directory}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
