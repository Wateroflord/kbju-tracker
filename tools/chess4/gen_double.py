import random, sys, json, time
sys.path.insert(0, '/tmp/gen4')
from rules4 import *
from gen import rel, pawn_ok, near, free_squares, gives_check, mate1

def army(pos, p, rnd, kfiles):
    kr = rnd.choice([0, 0, 1])
    kf = rnd.choice(kfiles)
    ks = rel(p, kr, kf)
    if pos.type[ks]: return False
    pos.put(ks, p, KING)
    for f in range(max(3, kf - 2), min(10, kf + 2) + 1):
        if rnd.random() < 0.55:
            s = rel(p, kr + 1, f)
            if pos.type[s] == EMPTY and pawn_ok(pos, p, s): pos.put(s, p, PAWN)
    for _ in range(rnd.randint(0, 2)):
        t = rnd.choice([ROOK, BISHOP, KNIGHT, PAWN])
        fs = [x for x in free_squares(pos) if rank_for(p, x) <= 3]
        s = rnd.choice(fs)
        if t == PAWN and not pawn_ok(pos, p, s): continue
        pos.put(s, p, t)
    return True

rnd = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 5)
res, seen = [], set()
t0 = time.time(); tries = 0
budget = int(sys.argv[1])
while time.time() - t0 < budget and len(res) < 12:
    tries += 1
    pos = Pos(FFA)
    # синие — на верхней половине левой стороны, жёлтые — на левой половине верха
    if not army(pos, 1, rnd, [7, 8, 9, 10]): continue
    if not army(pos, 2, rnd, [3, 4, 5, 6]): continue
    if not army(pos, 0, rnd, list(range(3, 11))): continue
    if not army(pos, 3, rnd, list(range(3, 11))): continue
    bk, yk = pos.king_sq(1), pos.king_sq(2)
    zone = [s for s in range(N * N) if VALID[s] and 3 <= row(s) <= 11 and col(s) <= 10]
    for _ in range(rnd.randint(2, 4)):
        t = rnd.choice([QUEEN, QUEEN, BISHOP, BISHOP, ROOK, KNIGHT])
        fs = [s for s in zone if pos.type[s] == EMPTY]
        pos.put(rnd.choice(fs), 0, t)
    if any(pos.in_check(p) for p in range(4)): continue
    if not pos.has_legal(1) or not pos.has_legal(2): continue
    mates, checks = mate1(pos, 2)
    if len(mates) != 1: continue
    m, n = mates[0]
    if n < 2: continue
    code = pos.to_code()
    if code in seen: continue
    seen.add(code)
    res.append({'code': code, 'move': mkmove(m), 'checks': checks, 'name': square_name(m[0]) + '-' + square_name(m[1])})
    print('double', len(res), f'{time.time()-t0:.0f}s', file=sys.stderr)
print(f'double: {len(res)} за {tries}', file=sys.stderr)
old = json.load(open('/tmp/gen4/double.json'))
json.dump(old + res, open('/tmp/gen4/double2.json', 'w'))
