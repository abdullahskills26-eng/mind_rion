#!/usr/bin/env python3
"""
Apply the Mindrion migrations to a Supabase project.

    python supabase/apply_migrations.py

Runs every file in supabase/migrations/ in numeric order. All of them are
idempotent, so re-running is safe -- that is deliberate, because during a
hackathon you will run them more than once.

Needs a direct Postgres connection (PostgREST cannot execute DDL):

    Supabase Dashboard -> Project Settings -> Database -> Connection string -> URI

    export DATABASE_URL='postgresql://postgres.[ref]:[password]@aws-0-[region].pooler.supabase.com:5432/postgres'
    python supabase/apply_migrations.py

If you would rather not install psycopg, run with --print and paste the output
into the Supabase SQL Editor. Same result.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

MIGRATIONS = Path(__file__).resolve().parent / "migrations"


def files() -> list[Path]:
    found = sorted(MIGRATIONS.glob("*.sql"))
    if not found:
        print(f"No .sql files in {MIGRATIONS}", file=sys.stderr)
        sys.exit(1)
    return found


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--print",
        dest="print_only",
        action="store_true",
        help="Print the combined SQL instead of executing it — paste into the SQL Editor",
    )
    parser.add_argument("--database-url", default=os.getenv("DATABASE_URL", ""))
    args = parser.parse_args()

    migrations = files()

    if args.print_only:
        for path in migrations:
            print(f"\n-- ============ {path.name} ============\n")
            print(path.read_text(encoding="utf-8"))
        return 0

    if not args.database_url:
        print(
            "DATABASE_URL is not set.\n\n"
            "  Supabase Dashboard -> Project Settings -> Database -> Connection string -> URI\n\n"
            "  export DATABASE_URL='postgresql://...'\n"
            "  python supabase/apply_migrations.py\n\n"
            "Or, with no database driver at all:\n\n"
            "  python supabase/apply_migrations.py --print\n"
            "  (then paste the output into the Supabase SQL Editor)",
            file=sys.stderr,
        )
        return 1

    try:
        import psycopg  # type: ignore
    except ImportError:
        print(
            "psycopg is not installed.\n\n"
            "  pip install 'psycopg[binary]'\n\n"
            "Or skip it entirely:\n\n"
            "  python supabase/apply_migrations.py --print\n"
            "  (then paste the output into the Supabase SQL Editor)",
            file=sys.stderr,
        )
        return 1

    print(f"Applying {len(migrations)} migrations...\n")

    with psycopg.connect(args.database_url, autocommit=False) as connection:
        for path in migrations:
            sql = path.read_text(encoding="utf-8")
            try:
                with connection.cursor() as cursor:
                    cursor.execute(sql)  # type: ignore[arg-type]
                connection.commit()
                print(f"  ok   {path.name}")
            except Exception as exc:  # noqa: BLE001
                connection.rollback()
                print(f"  FAIL {path.name}\n       {exc}", file=sys.stderr)
                return 1

    print("\nAll migrations applied. The question bank is seeded and the three")
    print("roles (student / teacher / parent) are live.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
