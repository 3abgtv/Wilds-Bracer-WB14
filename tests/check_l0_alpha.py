"""Compatibility entry point. Current SDK checks live in check_l0_sdk.py."""
if __package__:
    from .check_l0_sdk import run
else:
    from check_l0_sdk import run


if __name__ == "__main__":
    run()
