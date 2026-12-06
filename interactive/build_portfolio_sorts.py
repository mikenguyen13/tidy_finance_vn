"""Precompute portfolio-level aggregates for the interactive sort explorer.

The explorer in 11_univariate_portfolio_sort.qmd runs in the reader's browser
and cannot touch the licensed stock-level data. This script runs the chapter's
sorting procedure on the local SQLite database for every combination offered
in the explorer and writes only portfolio-level results to a small JSON file:

* monthly excess returns of each portfolio and of the high-minus-low spread,
* the time-series mean of each series with a Newey-West standard error and
  t-statistic,
* the average number of stocks per portfolio.

No stock identifiers, stock-level returns, or characteristics are written.
A portfolio-month is kept only if every portfolio in that sort has at least
``--min-stocks`` constituents; otherwise the whole month is dropped for that
configuration, so a published "portfolio" is never a single stock in disguise.

Run it from the book root after building the database (see the DataCore and
Accessing and Managing Financial Data chapters), then re-render the chapter:

    python interactive/build_portfolio_sorts.py
    quarto render 11_univariate_portfolio_sort.qmd

The output file is safe to commit: it holds aggregates only.
"""

from __future__ import annotations

import argparse
import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import pandas as pd
import statsmodels.api as sm

SORT_VARIABLES = {
    "beta_lag": "Market beta (lagged one month)",
    "mktcap_lag": "Market capitalization (lagged one month)",
}
N_PORTFOLIOS = (3, 5, 10)
WEIGHTINGS = {"vw": "Value-weighted", "ew": "Equal-weighted"}


def assign_portfolio(data: pd.DataFrame, sorting_variable: str, n_portfolios: int) -> pd.Series:
    """Assign portfolios to a bin between breakpoints.

    Same procedure as `assign_portfolio()` in the chapter, so the explorer's
    10-portfolio, value-weighted beta sort matches the chapter's decile sort.
    """
    breakpoints = np.quantile(
        data[sorting_variable].dropna(),
        np.linspace(0, 1, n_portfolios + 1),
        method="linear",
    )
    return pd.cut(
        data[sorting_variable],
        bins=breakpoints,
        labels=range(1, breakpoints.size),
        include_lowest=True,
        right=False,
    )


def load_data(db_path: Path) -> pd.DataFrame:
    con = sqlite3.connect(f"file:{db_path.as_posix()}?mode=ro", uri=True)
    try:
        prices_monthly = pd.read_sql_query(
            "SELECT symbol, date, ret_excess, mktcap_lag FROM prices_monthly",
            con,
            parse_dates={"date"},
        )
        beta = pd.read_sql_query(
            "SELECT symbol, date, beta FROM beta_monthly",
            con,
            parse_dates={"date"},
        )
    finally:
        con.close()

    # Lag beta by one month exactly as in the chapter.
    beta_lag = (
        beta.assign(date=lambda x: x["date"] + pd.DateOffset(months=1))
        .get(["symbol", "date", "beta"])
        .rename(columns={"beta": "beta_lag"})
        .dropna()
    )
    # Both sorts use the same universe (stocks with a lagged beta), so
    # differences in the explorer come from the sorting variable alone.
    return prices_monthly.merge(beta_lag, how="inner", on=["symbol", "date"]).dropna()


def newey_west(series: pd.Series, lags: int) -> tuple[float, float, float]:
    """Mean, Newey-West standard error, and t-statistic of a return series."""
    y = series.dropna().to_numpy()
    fit = sm.OLS(y, np.ones_like(y)).fit(cov_type="HAC", cov_kwds={"maxlags": lags})
    return float(fit.params[0]), float(fit.bse[0]), float(fit.tvalues[0])


def sort_once(data: pd.DataFrame, sorting_variable: str, n_portfolios: int, weighting: str,
              min_stocks: int) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Monthly portfolio returns (wide: date x portfolio) and constituent counts."""
    sorted_data = (
        data.groupby("date")
        .apply(lambda x: x.assign(portfolio=assign_portfolio(x, sorting_variable, n_portfolios)),
               include_groups=False)
        .reset_index(level="date")
        .dropna(subset=["portfolio"])
    )
    sorted_data["portfolio"] = sorted_data["portfolio"].astype(int)

    grouped = sorted_data.groupby(["date", "portfolio"])
    if weighting == "vw":
        returns = grouped.apply(
            lambda x: np.average(x["ret_excess"], weights=x["mktcap_lag"]),
            include_groups=False,
        )
    else:
        returns = grouped["ret_excess"].mean()
    counts = grouped.size()

    returns = returns.unstack("portfolio").reindex(columns=range(1, n_portfolios + 1))
    counts = counts.unstack("portfolio").reindex(columns=range(1, n_portfolios + 1)).fillna(0)

    # Keep a month only if every portfolio is a real portfolio.
    keep = (counts >= min_stocks).all(axis=1)
    return returns.loc[keep].sort_index(), counts.loc[keep].sort_index()


def build(db_path: Path, min_stocks: int, nw_lags: int, decimals: int) -> dict:
    data = load_data(db_path)
    months = sorted(data["date"].dt.to_period("M").unique())
    month_index = {m: i for i, m in enumerate(months)}

    def as_list(values: pd.Series) -> list:
        return [None if pd.isna(v) else round(float(v), decimals) for v in values]

    configs = {}
    for sorting_variable in SORT_VARIABLES:
        for n_portfolios in N_PORTFOLIOS:
            for weighting in WEIGHTINGS:
                returns, counts = sort_once(data, sorting_variable, n_portfolios, weighting, min_stocks)
                if returns.empty:
                    continue
                periods = returns.index.to_period("M")
                start, end = month_index[periods.min()], month_index[periods.max()]
                # Align on the full month grid between start and end; dropped months become null.
                grid = pd.PeriodIndex(months[start:end + 1], freq="M")
                returns_grid = returns.set_axis(periods).reindex(grid)

                portfolios = []
                for p in returns.columns:
                    mean, se, t = newey_west(returns[p], nw_lags)
                    portfolios.append({
                        "p": int(p),
                        "mean": round(mean, 8),
                        "se": round(se, 8),
                        "t": round(t, 4),
                        "avg_n": round(float(counts[p].mean()), 1),
                        "ret": as_list(returns_grid[p]),
                    })

                spread = returns[n_portfolios] - returns[1]
                mean, se, t = newey_west(spread, nw_lags)
                configs[f"{sorting_variable}-{n_portfolios}-{weighting}"] = {
                    "start": start,
                    "n_months": int(len(returns)),
                    "portfolios": portfolios,
                    "hml": {
                        "mean": round(mean, 8),
                        "se": round(se, 8),
                        "t": round(t, 4),
                        "ret": as_list((returns_grid[n_portfolios] - returns_grid[1])),
                    },
                }

    return {
        "meta": {
            "description": "Portfolio-level aggregates for the univariate sort explorer. "
                           "No stock-level data.",
            "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
            "return": "monthly excess return (decimal)",
            "min_stocks_per_portfolio": min_stocks,
            "newey_west_lags": nw_lags,
            "sort_variables": SORT_VARIABLES,
            "weightings": WEIGHTINGS,
            "n_portfolios": list(N_PORTFOLIOS),
        },
        "months": [str(m) for m in months],
        "configs": configs,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--db", type=Path, default=Path("data/tidy_finance_python.sqlite"))
    parser.add_argument("--out", type=Path, default=Path("interactive/portfolio_sorts.json"))
    parser.add_argument("--min-stocks", type=int, default=10,
                        help="minimum constituents in every portfolio for a month to be kept")
    parser.add_argument("--nw-lags", type=int, default=6)
    parser.add_argument("--decimals", type=int, default=6)
    args = parser.parse_args()

    if not args.db.exists():
        raise SystemExit(f"Database not found: {args.db}")

    result = build(args.db, args.min_stocks, args.nw_lags, args.decimals)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, separators=(",", ":")), encoding="utf-8")
    print(f"Wrote {args.out} ({args.out.stat().st_size / 1024:.0f} KB, "
          f"{len(result['configs'])} configurations, {len(result['months'])} months)")


if __name__ == "__main__":
    main()
