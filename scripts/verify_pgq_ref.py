def pagerank(adj: dict[str, list[str]], d: float = 0.85, iters: int = 50) -> dict[str, float]:
    nodes = list(adj.keys())
    n = len(nodes)
    ranks = {u: 1.0 / n for u in nodes}
    for _ in range(iters):
        new_ranks = {u: (1.0 - d) / n for u in nodes}
        for u, outs in adj.items():
            share = d * ranks[u] / len(outs)
            for v in outs:
                new_ranks[v] += share
        ranks = new_ranks
    return ranks


def main() -> None:
    adj = {"A": ["B", "C"], "B": ["C"], "C": ["A"]}
    pr = pagerank(adj)
    print({k: round(v, 6) for k, v in pr.items()})
    assert pr["C"] > pr["A"] > pr["B"]
    print("verify_pgq_ref OK")


if __name__ == "__main__":
    main()
