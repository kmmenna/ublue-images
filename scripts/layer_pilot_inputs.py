"""RPM input witnesses for the full online-build experiment."""

def inputs_equal(a, b):
    def snapshot(root):
        return {p.name: p.read_bytes() for p in sorted(root.glob('*.sha256'))}
    x, y = snapshot(a), snapshot(b)
    return bool(x and any(x.values()) and x == y)
