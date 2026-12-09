"""
Builds the synthetic WalletPulse dataset.

Writes three CSV files into ../data and the matching INSERT script
../sql/03_wallet_events.sql. Same seed -> same output, so the numbers in
docs/sample_output.md stay reproducible.

    python generator/make_wallet_data.py            # default seed 2026
    python generator/make_wallet_data.py --seed 7   # different universe
"""
import argparse
import csv
import heapq
import random
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

WINDOW_START = datetime(2026, 1, 1)
WINDOW_END = datetime(2026, 9, 30, 23, 59)

CITIES = [("Baku", 52), ("Sumqayit", 12), ("Ganja", 11), ("Mingachevir", 6),
          ("Lankaran", 6), ("Shaki", 5), ("Quba", 4), ("Shirvan", 4)]

# chance that a top-up is made in cash at a terminal; regions rely on cash more
CASH_HABIT = {"Baku": 0.08, "Sumqayit": 0.14, "Ganja": 0.20}

# trade_name, mcc_group, cashback %, typical ticket (min, max)
MERCHANTS = [
    ("Yasil Sebet Market", "GROCERY", 1.0, (6, 70)),
    ("Kend Bazari Online", "GROCERY", 0.0, (12, 90)),
    ("Gunluk Erzaq 24", "GROCERY", 0.0, (3, 35)),
    ("Duz Yol Taxi", "RIDE_HAILING", 3.0, (3, 18)),
    ("Sheher Ride", "RIDE_HAILING", 0.0, (3, 22)),
    ("Benzin Plus", "FUEL", 0.5, (20, 80)),
    ("Yanacaq Noqtesi", "FUEL", 0.0, (15, 70)),
    ("Tez Catdir", "FOOD_DELIVERY", 4.0, (9, 45)),
    ("Lezzet Qutusu", "FOOD_DELIVERY", 0.0, (8, 40)),
    ("Saglam Aptek", "PHARMACY", 0.0, (4, 60)),
    ("Dermanlar Evi", "PHARMACY", 0.0, (3, 50)),
    ("Kino Gecesi", "ENTERTAINMENT", 5.0, (8, 30)),
    ("Oyun Zonasi", "ENTERTAINMENT", 0.0, (5, 40)),
    ("Mobil Danisiq", "TELECOM", 2.0, (5, 30)),
    ("Ev Interneti Net", "TELECOM", 0.0, (20, 45)),
    ("Isiq Odenisi", "UTILITIES", 0.0, (15, 90)),
    ("Su Kanal Xidmeti", "UTILITIES", 0.0, (6, 25)),
    ("Qaz Hesabi", "UTILITIES", 0.0, (10, 60)),
]
BILLERS = {"TELECOM", "UTILITIES"}

# Each persona: weekly purchase rate, preferred mcc groups (weighted),
# monthly chance of drifting to dormant, P2P appetite.
PERSONAS = {
    "commuter": dict(weekly=3.2, mix={"RIDE_HAILING": 5, "FUEL": 3, "GROCERY": 2, "FOOD_DELIVERY": 1}, fade=0.04, p2p=0.15),
    "household": dict(weekly=2.6, mix={"GROCERY": 6, "PHARMACY": 2, "FUEL": 1, "ENTERTAINMENT": 1}, fade=0.03, p2p=0.10),
    "student": dict(weekly=2.2, mix={"FOOD_DELIVERY": 4, "ENTERTAINMENT": 3, "RIDE_HAILING": 2, "GROCERY": 1}, fade=0.07, p2p=0.45),
    "occasional": dict(weekly=0.6, mix={"GROCERY": 2, "PHARMACY": 1, "FOOD_DELIVERY": 1}, fade=0.12, p2p=0.05),
}
PERSONA_WEIGHTS = {"commuter": 30, "household": 35, "student": 20, "occasional": 15}


@dataclass
class Member:
    member_no: int
    signup_on: date
    home_city: str
    kyc_tier: str
    birth_year: int
    referred_by: int | None
    persona: str
    balance: float = 0.0
    dormant_from: datetime | None = None
    bills: list = field(default_factory=list)
    allowance_day: int = 0


def weighted(rng, mapping):
    keys = list(mapping)
    return rng.choices(keys, weights=[mapping[k] for k in keys])[0]


def money(value):
    return round(value + 1e-9, 2)


def build_members(rng, count):
    members = []
    first_signup = date(2025, 10, 1)
    span_days = (date(2026, 8, 31) - first_signup).days
    for no in range(1001, 1001 + count):
        persona = weighted(rng, PERSONA_WEIGHTS)
        # signups lean towards the first months, the app was launched in autumn
        signup = first_signup + timedelta(days=int(span_days * rng.random() ** 1.6))
        if persona == "student":
            birth_year = rng.randint(2000, 2007)
        else:
            birth_year = rng.randint(1964, 2001)
        referrer = None
        earlier = [m for m in members if m.signup_on < signup]
        if earlier and rng.random() < 0.22:
            referrer = rng.choice(earlier).member_no
        tier = rng.choices(["BASIC", "VERIFIED", "PLUS"], weights=[30, 55, 15])[0]
        city = rng.choices([c for c, _ in CITIES], weights=[w for _, w in CITIES])[0]
        members.append(Member(no, signup, city, tier, birth_year, referrer, persona))
    return members


def topup_amount(rng, shortfall, tier):
    # people rarely top up the exact shortfall; they pick a round number
    habit = {"BASIC": (20, 30, 50), "VERIFIED": (30, 50, 100), "PLUS": (50, 100, 200)}[tier]
    amount = float(rng.choice(habit))
    while amount < shortfall:
        amount += 50
    return amount


class EventLog:
    def __init__(self):
        self.rows = []
        self.next_no = 500001

    def add(self, member, kind, ts, value, channel="APP", state="DONE",
            merchant=None, counterpart=None):
        self.rows.append(dict(event_no=self.next_no, member_no=member.member_no,
                              kind_code=kind, merchant_ref=merchant,
                              counterpart_no=counterpart, event_ts=ts,
                              value_azn=money(value), channel=channel, event_state=state))
        self.next_no += 1
        if state != "DONE":
            return
        if kind in ("TOPUP_CARD", "TOPUP_CASH", "P2P_IN", "CASHBACK"):
            member.balance = money(member.balance + value)
        else:
            member.balance = money(member.balance - value)


def ensure_funds(rng, log, member, need, ts):
    if member.balance >= need:
        return
    shortfall = need - member.balance
    cash_odds = CASH_HABIT.get(member.home_city, 0.30)
    if member.birth_year < 1980:
        cash_odds += 0.10
    kind = "TOPUP_CASH" if rng.random() < cash_odds else "TOPUP_CARD"
    channel = "TERMINAL" if kind == "TOPUP_CASH" else rng.choice(["APP", "APP", "WEB"])
    log.add(member, kind, ts - timedelta(minutes=rng.randint(2, 90)),
            topup_amount(rng, shortfall, member.kyc_tier), channel=channel)


def random_moment(rng, day):
    # evenings are busier than mornings
    hour = rng.choices(range(7, 24), weights=[2, 4, 4, 3, 3, 5, 5, 3, 3, 4, 6, 7, 8, 7, 5, 3, 2])[0]
    return datetime(day.year, day.month, day.day, hour, rng.randint(0, 59))


def plan_day(rng, day, members, by_group):
    """Everything members intend to do on one day, as (time, seq, action, member, extra)."""
    plans = []
    for member in members:
        if member.signup_on > day or member.dormant_from:
            continue
        profile = PERSONAS[member.persona]
        if day.day == 1 and rng.random() < profile["fade"]:
            member.dormant_from = datetime(day.year, day.month, day.day)
            continue
        if rng.random() < profile["weekly"] / 7:
            shop = rng.choice(by_group[weighted(rng, profile["mix"])])
            plans.append((random_moment(rng, day), "purchase", member, shop))
        for bill in member.bills:
            if day.day == bill["bill_day"]:
                plans.append((random_moment(rng, day), "bill", member, bill))
        if rng.random() < profile["p2p"] / 7:
            plans.append((random_moment(rng, day), "p2p", member, None))
        if day.day == member.allowance_day:
            plans.append((random_moment(rng, day), "allowance", member, None))
        if member.balance > 60 and rng.random() < 0.03:
            plans.append((random_moment(rng, day), "withdraw", member, None))
    return plans


def simulate(rng, members, merchants):
    log = EventLog()
    by_group = {}
    for m in merchants:
        by_group.setdefault(m["mcc_group"], []).append(m)
    billers = [m for m in merchants if m["mcc_group"] in BILLERS]
    for member in members:
        member.bills = rng.sample(billers, k=rng.randint(0, 3))
        # most students get a monthly transfer from a parent's wallet
        if member.persona == "student" and rng.random() < 0.7:
            member.allowance_day = rng.randint(1, 28)
    parents = [m for m in members if m.persona in ("household", "commuter") and m.birth_year < 1985]

    seq = 0
    day = WINDOW_START.date()
    while day <= WINDOW_END.date():
        queue = []
        for ts, action, member, extra in plan_day(rng, day, members, by_group):
            seq += 1
            heapq.heappush(queue, (ts, seq, action, member, extra))

        # Processing strictly by time keeps the reconstructed balance >= 0.
        # Top-ups are stamped a bit earlier and retries a bit later than the
        # moment they are processed, which can only make earlier balances higher.
        while queue:
            ts, _, action, member, extra = heapq.heappop(queue)
            if action == "purchase":
                low, high = extra["ticket"]
                value = rng.uniform(low, high)
                channel = "APP" if rng.random() < 0.85 else "WEB"
                if rng.random() < 0.025:
                    log.add(member, "PURCHASE", ts, value, channel=channel, state="FAILED", merchant=extra["merchant_ref"])
                    ts += timedelta(minutes=rng.randint(1, 15))
                ensure_funds(rng, log, member, value, ts)
                state = "REVERSED" if rng.random() < 0.012 else "DONE"
                log.add(member, "PURCHASE", ts, value, channel=channel, state=state, merchant=extra["merchant_ref"])
                # cashback programme is not available for BASIC (unverified) wallets
                if state == "DONE" and extra["cashback_pct"] > 0 and member.kyc_tier != "BASIC" and value >= 5:
                    back = money(value * extra["cashback_pct"] / 100)
                    if back >= 0.01:
                        seq += 1
                        heapq.heappush(queue, (ts + timedelta(minutes=rng.randint(1, 30)), seq, "cashback", member,
                                               (extra["merchant_ref"], back)))
            elif action == "cashback":
                merchant_ref, back = extra
                log.add(member, "CASHBACK", ts, back, merchant=merchant_ref)
            elif action == "bill":
                low, high = extra["ticket"]
                value = rng.uniform(low, high)
                ensure_funds(rng, log, member, value, ts)
                log.add(member, "BILL_PAY", ts, value, merchant=extra["merchant_ref"])
            elif action == "p2p":
                peers = [p for p in members if p is not member and p.signup_on <= day and not p.dormant_from]
                if not peers:
                    continue
                friend = rng.choice(peers)
                value = float(rng.choice([5, 10, 10, 15, 20, 25, 30, 50]))
                ensure_funds(rng, log, member, value, ts)
                log.add(member, "P2P_OUT", ts, value, counterpart=friend.member_no)
                log.add(friend, "P2P_IN", ts, value, counterpart=member.member_no)
            elif action == "allowance":
                # pick a parent whose wallet is open; otherwise skip this month
                parent = rng.choice(parents)
                if parent.signup_on > day or parent.dormant_from:
                    continue
                value = float(rng.choice([60, 80, 100, 100, 120, 150]))
                ensure_funds(rng, log, parent, value, ts)
                log.add(parent, "P2P_OUT", ts, value, counterpart=member.member_no)
                log.add(member, "P2P_IN", ts, value, counterpart=parent.member_no)
            elif action == "withdraw" and member.balance > 60:
                log.add(member, "WITHDRAW", ts, money(member.balance * rng.uniform(0.4, 0.9)), channel="TERMINAL")
        day += timedelta(days=1)

    rows = [r for r in log.rows if WINDOW_START <= r["event_ts"] <= WINDOW_END]
    rows.sort(key=lambda r: (r["event_ts"], r["event_no"]))
    for no, row in enumerate(rows, start=500001):
        row["event_no"] = no
    return rows


def build_merchants(rng):
    out = []
    for i, (name, group, cashback, ticket) in enumerate(MERCHANTS, start=1):
        out.append(dict(merchant_ref=f"MR{i:04d}", trade_name=name, mcc_group=group,
                        cashback_pct=cashback, ticket=ticket, bill_day=rng.randint(3, 25)))
    return out


def write_csv(path, rows, columns):
    with path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=columns, extrasaction="ignore")
        writer.writeheader()
        for row in rows:
            writer.writerow(row)


def sql_literal(value):
    if value is None:
        return "NULL"
    if isinstance(value, datetime):
        return f"TO_DATE('{value:%Y-%m-%d %H:%M}','YYYY-MM-DD HH24:MI')"
    if isinstance(value, date):
        return f"DATE '{value:%Y-%m-%d}'"
    if isinstance(value, (int, float)):
        return f"{value:.2f}" if isinstance(value, float) else str(value)
    return "'" + str(value).replace("'", "''") + "'"


def write_insert_script(path, members, merchants, events):
    lines = [
        "-- Generated by generator/make_wallet_data.py. Do not edit by hand.",
        "SET DEFINE OFF",
        "",
    ]
    for m in merchants:
        lines.append("INSERT INTO wp_merchant (merchant_ref, trade_name, mcc_group, cashback_pct) VALUES ("
                     f"{sql_literal(m['merchant_ref'])}, {sql_literal(m['trade_name'])}, "
                     f"{sql_literal(m['mcc_group'])}, {m['cashback_pct']:.2f});")
    lines.append("")
    # referrers always sign up earlier, so insert order keeps the self FK happy
    for m in sorted(members, key=lambda x: x.signup_on):
        lines.append("INSERT INTO wp_member (member_no, signup_on, home_city, kyc_tier, birth_year, referred_by) VALUES ("
                     f"{m.member_no}, {sql_literal(m.signup_on)}, {sql_literal(m.home_city)}, "
                     f"{sql_literal(m.kyc_tier)}, {m.birth_year}, {sql_literal(m.referred_by)});")
    lines.append("COMMIT;")
    lines.append("")
    # INSERT ALL in chunks: ~250 statements instead of 25k single inserts,
    # SQL Developer runs it in seconds. 100 rows x 9 columns stays under
    # Oracle's 999-column limit for one multi-table insert.
    for start in range(0, len(events), 100):
        lines.append("INSERT ALL")
        for e in events[start:start + 100]:
            lines.append(f"  INTO wp_wallet_event VALUES ({e['event_no']}, {e['member_no']}, {sql_literal(e['kind_code'])}, "
                         f"{sql_literal(e['merchant_ref'])}, {sql_literal(e['counterpart_no'])}, {sql_literal(e['event_ts'])}, "
                         f"{e['value_azn']:.2f}, {sql_literal(e['channel'])}, {sql_literal(e['event_state'])})")
        lines.append("SELECT * FROM dual;")
    lines.append("COMMIT;")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__.strip().splitlines()[0])
    parser.add_argument("--seed", type=int, default=2026)
    parser.add_argument("--members", type=int, default=180)
    args = parser.parse_args()

    rng = random.Random(args.seed)
    merchants = build_merchants(rng)
    members = build_members(rng, args.members)
    events = simulate(rng, members, merchants)

    data_dir = ROOT / "data"
    data_dir.mkdir(exist_ok=True)
    write_csv(data_dir / "merchants.csv", merchants, ["merchant_ref", "trade_name", "mcc_group", "cashback_pct"])
    write_csv(data_dir / "members.csv", [vars(m) for m in members],
              ["member_no", "signup_on", "home_city", "kyc_tier", "birth_year", "referred_by"])
    write_csv(data_dir / "wallet_events.csv",
              [{**e, "event_ts": f"{e['event_ts']:%Y-%m-%d %H:%M}", "value_azn": f"{e['value_azn']:.2f}"} for e in events],
              ["event_no", "member_no", "kind_code", "merchant_ref", "counterpart_no",
               "event_ts", "value_azn", "channel", "event_state"])
    write_insert_script(ROOT / "sql" / "03_wallet_events.sql", members, merchants, events)

    print(f"members={len(members)} merchants={len(merchants)} events={len(events)}")


if __name__ == "__main__":
    main()
