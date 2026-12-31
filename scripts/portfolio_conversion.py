"""Compare aggregate cohorts offline. No account IDs, transaction/holding data or network."""
import argparse
import json
from decimal import Decimal, ROUND_HALF_UP

RATES = {
    'download_per_page_view': ('first_downloads', 'page_views'),
    'first_holding': ('activated', 'first_downloads'),
    'third_holding': ('third_holding_users', 'activated'),
    'trial_start': ('trial_starts', 'paywall_viewers'),
    'trial_conversion': ('paid_after_trial', 'mature_trials'),
    'retained_d7': ('active_d7', 'eligible_d7'),
    'retained_d30': ('active_d30', 'eligible_d30'),
}


def calculate(row):
    def ratio(a, b, factor):
        if row.get(a) is None or not row.get(b):
            return None
        value = Decimal(str(row[a])) * factor / Decimal(str(row[b]))
        return float(value.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP))

    result = {name: row[name] for name in ['region', 'cohort', 'variant', 'currency']}
    for num, den in RATES.values():
        for key in (num, den):
            value = row.get(key)
            if value is not None and (type(value) is not int or value < 0):
                raise ValueError(f'{key} must be a nonnegative integer')
        if den != 'page_views' and row.get(den) is not None and (row.get(num) or 0) > row[den]:
            raise ValueError(f'{num} exceeds {den}')
    result['rates_pct'] = {key: ratio(a, b, 100) for key, (a, b) in RATES.items()}
    result['proceeds_per_download'] = ratio('proceeds', 'first_downloads', 1)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cohorts', type=argparse.FileType('r'))
    rows = json.load(parser.parse_args().cohorts)
    print(json.dumps([calculate(r) for r in rows], ensure_ascii=False, indent=2, allow_nan=False))
