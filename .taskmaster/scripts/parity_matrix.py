from pathlib import Path


def split_table_row(line):
    cells = []
    current = []
    in_code = False
    for char in line.strip().strip("|"):
        if char == "`":
            in_code = not in_code
            current.append(char)
        elif char == "|" and not in_code:
            cells.append("".join(current).strip())
            current = []
        else:
            current.append(char)
    cells.append("".join(current).strip())
    return cells


def parse_matrix_rows(path, fail):
    path = Path(path)
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("| ") or line.startswith("| ID ") or line.startswith("| ---"):
            continue
        cells = split_table_row(line)
        if len(cells) < 8:
            continue
        if len(cells) != 8:
            fail(f"malformed parity matrix row has {len(cells)} columns: {cells[0] if cells else '<empty>'}")
        rows.append(cells)
    if not rows:
        fail("parity matrix contains no rows")
    return rows


def matrix_row_ids(path, fail):
    return {row[0] for row in parse_matrix_rows(path, fail)}
