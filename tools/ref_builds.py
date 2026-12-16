"""Verified binary identities. Engine compatibility still requires in-game testing."""
BUILDS = {
    "748d6543b45a5ddd6b2d5170d1ba16ed56219c7f0d52141797a95c3bda189e5f":
        ("2026-11-04", "f00d6bee503125180621a6666779499f9a30881d"),
    "230886a5bef0c34bac89e76d114d5ab251c59380d10ee34502a5201c4d2514b2":
        ("Nightly 01473", "c79beac7c6e7cc9b12c4931006fba33d731a5adf"),
}


def identify(digest: str, revision: bytes | None = None) -> tuple[str, str]:
    if digest not in BUILDS:
        raise ValueError(f"Unrecognized REFramework dinput8.dll SHA-256: {digest}")
    label, commit = BUILDS[digest]
    if revision is not None and revision.strip() != commit.encode("ascii"):
        raise ValueError(f"REFramework revision mismatch for {label}")
    return label, commit
