#!/usr/bin/env python3
"""İz üreteci ve bağımsız denetleyici.

Otomatları bilmez: geçerli izler küçük bir istemci benzetimiyle üretilir, etiketler
ise kuralların "geriye bakarak" yazılmış ikinci bir gerçekleştirimiyle verilir.
Böylece Swift izleyicisi kendi kendisiyle karşılaştırılmamış olur.

Kullanım: izler.py [iz_sayisi] [tohum] > izler.jsonl
"""
import json
import random
import sys

MAX_RETRY = 2
SESSION = {"login", "logout", "refresh", "refresh_ok", "refresh_fail"}
FINAL = {"response", "error", "cancel"}


def split(event):
    symbol, _, rid = event.partition(":")
    return symbol, rid


def allowed(past, event):
    """past geçerliyken event gelebilir mi? Yalnızca geçmişe bakılarak karar verilir."""
    symbol, rid = split(event)
    session = [s for s, _ in past if s in SESSION]
    gate = next((s for s in reversed(session) if s in ("login", "logout")), "logout")
    last = session[-1] if session else "logout"
    own = [s for s, r in past if r == rid and s not in SESSION]
    previous = own[-1] if own else None

    if symbol == "login":
        return gate == "logout"
    if symbol == "logout":
        return gate == "login"
    if symbol == "refresh":
        return gate == "login" and last not in ("refresh", "refresh_fail")
    if symbol in ("refresh_ok", "refresh_fail"):
        return last == "refresh"
    if symbol == "request":
        return gate == "login" and last != "refresh_fail" and (previous is None or previous in FINAL)
    if symbol in ("response", "unauthorized"):
        return previous in ("request", "retry")
    if symbol in ("error", "cancel"):
        return previous in ("request", "retry", "unauthorized")
    if symbol == "retry":
        if previous != "unauthorized" or last != "refresh_ok":
            return False
        ok_at = max(i for i, (s, _) in enumerate(past) if s == "refresh_ok")
        own_401 = max(i for i, (s, r) in enumerate(past) if s == "unauthorized" and r == rid)
        since = max(i for i, (s, r) in enumerate(past)
                    if s in ("login", "logout") or (s == "request" and r == rid))
        used = sum(1 for s, r in past[since:] if s == "retry" and r == rid)
        return own_401 < ok_at and used < MAX_RETRY
    raise ValueError(symbol)


def judge(trace):
    past = []
    for i, event in enumerate(trace):
        if not allowed(past, event):
            return "violation", i
        past.append(split(event))
    gate = next((s for s, _ in reversed(past) if s in ("login", "logout")), "logout")
    last_own = {r: s for s, r in past if s not in SESSION}
    done = gate == "logout" and all(s in FINAL for s in last_own.values())
    return ("complete" if done else "open"), None


def simulate(rng, level):
    """En çok `level` eş zamanlı isteği olan, kurallara uyan bir istemcinin izi."""
    out, serial = [], 0
    for _ in range(rng.randint(1, 2)):
        out.append("login")
        todo = rng.randint(2, 4 + 2 * level)
        waiting, blocked, tries = [], [], {}
        refreshing = dead = False
        while waiting or blocked or refreshing or (todo and not dead):
            choices = []
            if todo and not dead and len(waiting) + len(blocked) < level:
                choices += ["request"] * 3
            if waiting:
                choices += ["finish"] * 3
            if blocked and not refreshing:
                choices += ["refresh"] * 2
            if refreshing:
                choices += ["refresh_end"] * 2
            pick = rng.choice(choices)
            if pick == "request":
                serial, todo = serial + 1, todo - 1
                rid = f"r{serial}"
                waiting.append(rid)
                tries[rid] = 0
                out.append(f"request:{rid}")
            elif pick == "finish":
                rid = waiting.pop(rng.randrange(len(waiting)))
                result = rng.choices(["response", "unauthorized", "error", "cancel"], [60, 25, 8, 7])[0]
                out.append(f"{result}:{rid}")
                if result == "unauthorized":
                    if dead or tries[rid] == MAX_RETRY:
                        out.append(f"error:{rid}")
                    else:
                        blocked.append(rid)
            elif pick == "refresh":
                refreshing = True
                out.append("refresh")
            else:
                refreshing = False
                dead = rng.random() < 0.12
                out.append("refresh_fail" if dead else "refresh_ok")
                rng.shuffle(blocked)
                for rid in blocked:
                    if dead:
                        out.append(f"error:{rid}")
                    else:
                        tries[rid] += 1
                        out.append(f"retry:{rid}")
                        waiting.append(rid)
                blocked = []
        out.append("logout")
    return out


def mutate(rng, trace, kind):
    t = list(trace)
    if kind == "silme":
        del t[rng.randrange(len(t))]
    elif kind == "tekrar":
        i = rng.randrange(len(t))
        t.insert(i, t[i])
    elif kind == "takas":
        i = rng.randrange(len(t) - 1)
        t[i], t[i + 1] = t[i + 1], t[i]
    return t


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 1000
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 42)
    for level in (1, 2, 4, 8):
        for _ in range(count):
            valid = simulate(rng, level)
            assert judge(valid) == ("complete", None), valid
            for kind in ("yok", "silme", "takas", "tekrar"):
                trace = mutate(rng, valid, kind)
                verdict, index = judge(trace)
                print(json.dumps({"level": level, "mutation": kind, "verdict": verdict,
                                  "index": index, "events": trace}))


if __name__ == "__main__":
    main()
