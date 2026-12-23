"""Assemble the CrowdSec updater from the Nix runtime closure."""

import shutil

import rootfs


def main() -> None:
    args = rootfs.parse_arguments()
    rootfs.prepare_base_rootfs(
        args.destination,
        args.build_user,
        args.build_uid,
        args.build_gid,
        shell="/sbin/nologin",
    )

    bin_dir = args.destination / "usr/local/bin"
    shutil.copy2("signatures.py", bin_dir)

    entrypoint = bin_dir / "update-waf"
    shutil.copy2("update-waf.py", entrypoint)
    entrypoint.chmod(0o555)


if __name__ == "__main__":
    main()
