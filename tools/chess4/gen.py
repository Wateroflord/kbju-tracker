import random, sys, json, time
sys.path.insert(0, '/tmp/gen4')
from rules4 import *

def rel(p, rank, file):
    # (горизонталь от игрока, вертикаль) -> клетка
    if p == 0: return sq(rank, file)
    if p == 1: return sq(file, rank)
    if p == 2: return sq(13 - rank, file)
    return sq(file, 13 - rank)

def free_squares(pos):
    return [s for s in range(N * N) if VALID[s] and pos.type[s] == EMPTY]

def pawn_ok(pos, p, s):
    rk = rank_for(p, s)
    return 1 <= rk < pos.promo_rank()

def random_army(pos, p, rnd, extra):
    # король в своём лагере, пешки-щит, пара фигур
    kr = rnd.choice([0, 0, 1])
    kf = rnd.randint(3, 10)
    ks = rel(p, kr, kf)
    if pos.type[ks]: return False
    pos.put(ks, p, KING)
    for f in range(max(3, kf - 2), min(10, kf + 2) + 1):
        if rnd.random() < 0.65:
            r = kr + 1 + (1 if rnd.random() < 0.25 else 0)
            s = rel(p, r, f)
            if pos.type[s] == EMPTY and pawn_ok(pos, p, s): pos.put(s, p, PAWN)
    for _ in range(extra):
        t = rnd.choice([QUEEN, ROOK, ROOK, BISHOP, BISHOP, KNIGHT, KNIGHT, PAWN])
        fs = [x for x in free_squares(pos) if rank_for(p, x) <= 4]
        s = rnd.choice(fs)
        if t == PAWN and not pawn_ok(pos, p, s): continue
        pos.put(s, p, t)
    return True

def near(s, d):
    r, c = row(s), col(s)
    return [x for x in range(N * N) if VALID[x] and abs(row(x) - r) <= d and abs(col(x) - c) <= d]

def candidate(mode, rnd, attackers=(2, 4)):
    pos = Pos(mode)
    for p in range(4):
        if not random_army(pos, p, rnd, rnd.randint(1, 3)): return None
    # атакующие фигуры красных рядом с королём синих
    bk = pos.king_sq(1)
    zone = near(bk, 4)
    for _ in range(rnd.randint(*attackers)):
        t = rnd.choice([QUEEN, QUEEN, ROOK, ROOK, BISHOP, KNIGHT, KNIGHT])
        fs = [s for s in zone if pos.type[s] == EMPTY]
        if not fs: break
        pos.put(rnd.choice(fs), 0, t)
    # пара защитников синих
    for _ in range(rnd.randint(0, 2)):
        t = rnd.choice([ROOK, BISHOP, KNIGHT, QUEEN])
        fs = [s for s in near(bk, 3) if pos.type[s] == EMPTY]
        if fs: pos.put(rnd.choice(fs), 1, t)
    pos.turn = 0
    for p in range(4):
        if pos.in_check(p): return None
    return pos

def gives_check(q, target):
    k = q.king_sq(target)
    return k >= 0 and q.attacked(k, q.attackers_of(target))

def mate1(pos, want=1):
    mates, checks = [], 0
    for m in pos.legal(0):
        q = pos.made(m)
        if not gives_check(q, 1): continue
        checks += 1
        n, _, tag = after_move_mates(pos, 0, m)
        if n >= want and tag != 'stalemate': mates.append((m, n))
    return mates, checks

def gen_mate1(mode, count, seed, want=1, budget=120):
    rnd = random.Random(seed)
    res, seen = [], set()
    t0 = time.time()
    tries = 0
    while len(res) < count and time.time() - t0 < budget:
        tries += 1
        pos = candidate(mode, rnd)
        if pos is None: continue
        if not pos.has_legal(1): continue
        mates, checks = mate1(pos, want)
        if len(mates) != 1 or checks < 2: continue
        m, n = mates[0]
        if want == 2 and n < 2: continue
        if want == 1 and n != 1 and mode == FFA: continue
        code = pos.to_code()
        if code in seen: continue
        seen.add(code)
        res.append({'code': code, 'move': mkmove(m), 'checks': checks, 'name': square_name(m[0]) + '-' + square_name(m[1])})
    print(f'mode={mode} want={want}: {len(res)} за {tries} попыток, {time.time()-t0:.0f}с', file=sys.stderr)
    return res

def yellow_mates_green(q):
    # ход жёлтых, после которого у зелёных мат (в «2 на 2» — победа)
    for m in q.legal(2):
        n, _, tag = after_move_mates(q, 2, m)
        if tag == 'win': return m
    return None

def gen_team2(count, seed, budget=300):
    rnd = random.Random(seed)
    res, seen = [], set()
    t0 = time.time()
    tries = 0
    while len(res) < count and time.time() - t0 < budget:
        tries += 1
        pos = Pos(TEAMS)
        ok = all(random_army(pos, p, rnd, rnd.randint(1, 3)) for p in range(4))
        if not ok: continue
        gk = pos.king_sq(3)
        zone = near(gk, 5)
        for owner in (0, 2):
            for _ in range(rnd.randint(1, 3)):
                t = rnd.choice([QUEEN, ROOK, ROOK, BISHOP, KNIGHT])
                fs = [s for s in zone if pos.type[s] == EMPTY]
                if fs: pos.put(rnd.choice(fs), owner, t)
        for _ in range(rnd.randint(1, 2)):
            t = rnd.choice([ROOK, BISHOP, KNIGHT, QUEEN])
            fs = [s for s in near(gk, 4) if pos.type[s] == EMPTY]
            if fs: pos.put(rnd.choice(fs), rnd.choice([1, 3]), t)
        pos.turn = 0
        if any(pos.in_check(p) for p in range(4)): continue
        # у жёлтых уже есть угроза мата зелёным
        y = pos.copy(); y.turn = 2
        if yellow_mates_green(y) is None: continue
        # красные не могут сразу поставить мат синим
        if any(after_move_mates(pos, 0, m)[2] == 'win' for m in pos.legal(0)): continue
        good = []
        for m1 in pos.legal(0):
            q = pos.made(m1)
            replies = q.legal(1)
            if not replies: break  # мат или пат синим — не то
            works = True
            for b in replies:
                r = q.made(b)
                if yellow_mates_green(r) is None:
                    works = False
                    break
            if works:
                good.append(m1)
                if len(good) > 1: break
        if len(good) != 1: continue
        code = pos.to_code()
        if code in seen: continue
        seen.add(code)
        m1 = good[0]
        q = pos.made(m1)
        b = q.legal(1)[0]
        m2 = yellow_mates_green(q.made(b))
        res.append({'code': code, 'move': mkmove(m1), 'name': square_name(m1[0]) + '-' + square_name(m1[1]), 'reply': mkmove(b), 'move2': mkmove(m2)})
        print('  team2', len(res), f'{time.time()-t0:.0f}s', file=sys.stderr)
    print(f'team2: {len(res)} за {tries} попыток, {time.time()-t0:.0f}с', file=sys.stderr)
    return res

if __name__ == '__main__':
    what = sys.argv[1]
    if what == 'm1ffa': out = gen_mate1(FFA, int(sys.argv[2]), 11, budget=int(sys.argv[3]))
    elif what == 'm1teams': out = gen_mate1(TEAMS, int(sys.argv[2]), 22, budget=int(sys.argv[3]))
    elif what == 'double': out = gen_mate1(FFA, int(sys.argv[2]), 33, want=2, budget=int(sys.argv[3]))
    elif what == 'team2': out = gen_team2(int(sys.argv[2]), 44, budget=int(sys.argv[3]))
    json.dump(out, open(f'/tmp/gen4/{what}.json', 'w'))
