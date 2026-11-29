import random, sys, json, time
sys.path.insert(0, '/tmp/gen4')
from rules4 import *
from gen import rel, pawn_ok, near, free_squares, random_army

def red_mates(pos):
    for m in pos.legal(0):
        n, _, tag = after_move_mates(pos, 0, m)
        if n > 0 or tag == 'win': return True
    return False

def candidate4(rnd, extra_red=(2, 4), extra_all=(2, 4)):
    pos = Pos(FFA)
    for p in range(4):
        if not random_army(pos, p, rnd, rnd.randint(*extra_all)): return None
    for _ in range(rnd.randint(*extra_red)):
        t = rnd.choice([QUEEN, ROOK, BISHOP, KNIGHT, KNIGHT, BISHOP])
        fs = [s for s in free_squares(pos) if 3 <= row(s) <= 10 and 3 <= col(s) <= 10]
        pos.put(rnd.choice(fs), 0, t)
    for _ in range(rnd.randint(2, 5)):
        o = rnd.choice([1, 2, 3])
        t = rnd.choice([QUEEN, ROOK, ROOK, BISHOP, KNIGHT])
        fs = [s for s in free_squares(pos) if 3 <= row(s) <= 10 and 3 <= col(s) <= 10]
        pos.put(rnd.choice(fs), o, t)
    pos.turn = 0
    if any(pos.in_check(p) for p in range(4)): return None
    return pos

def gen_kind(kind, count, seed, budget):
    rnd = random.Random(seed)
    res, seen, tries = [], set(), 0
    t0 = time.time()
    while len(res) < count and time.time() - t0 < budget:
        tries += 1
        pos = candidate4(rnd)
        if pos is None: continue
        legal = pos.legal(0)
        wins = [m for m in legal if wins_piece(pos, m)]
        if kind == 'win':
            if len(wins) != 1: continue
            # ловушка: есть и невыгодное взятие ценной фигуры
            traps = [m for m in legal if pos.type[m[1]] not in (EMPTY, KING) and pos.owner[m[1]] != DEAD and CAP_POINTS[pos.type[m[1]]] >= 3 and m not in wins]
            if not traps: continue
            sol = wins[0]
        else:
            if wins: continue
            forks = [m for m in legal if fork_good(pos, m)]
            if len(forks) != 1: continue
            sol = forks[0]
        if red_mates(pos): continue
        code = pos.to_code()
        if code in seen: continue
        seen.add(code)
        res.append({'code': code, 'move': mkmove(sol), 'name': square_name(sol[0]) + '-' + square_name(sol[1])})
    print(f'{kind}: {len(res)} за {tries}, {time.time()-t0:.0f}с', file=sys.stderr)
    return res

def green_mates_red(q):
    # ход зелёных (последний живой перед красными), после которого красным мат
    for m in q.legal(3):
        n, _, tag = after_move_mates(q, 3, m)
        if n > 0: return True
    return False

def gen_defense(count, seed, budget):
    rnd = random.Random(seed)
    res, seen, tries = [], set(), 0
    t0 = time.time()
    while len(res) < count and time.time() - t0 < budget:
        tries += 1
        pos = Pos(FFA)
        if not random_army(pos, 0, rnd, rnd.randint(1, 3)): continue
        if not random_army(pos, 3, rnd, rnd.randint(0, 2)): continue
        # синие и жёлтые уже выбыли: их серые фигуры остались на доске
        for _ in range(rnd.randint(2, 6)):
            t = rnd.choice([PAWN, PAWN, ROOK, BISHOP, KNIGHT, KING])
            fs = [s for s in free_squares(pos)]
            pos.put(rnd.choice(fs), DEAD, t)
        pos.out[1] = pos.out[2] = True
        rk = pos.king_sq(0)
        zone = [s for s in near(rk, 4) if pos.type[s] == EMPTY]
        for _ in range(rnd.randint(2, 3)):
            t = rnd.choice([QUEEN, QUEEN, ROOK, ROOK, BISHOP, KNIGHT])
            if not zone: break
            s = rnd.choice(zone); zone.remove(s)
            pos.put(s, 3, t)
        pos.turn = 0
        if pos.in_check(0) or pos.in_check(3): continue
        # угроза: если бы ходили зелёные — мат красным
        g = pos.copy(); g.turn = 3
        if not green_mates_red(g): continue
        if red_mates(pos): continue
        legal = pos.legal(0)
        if len(legal) < 4: continue
        good = []
        for m in legal:
            q = pos.made(m)
            if not q.legal(3): good = None; break   # пат/мат зелёным — не то
            if not green_mates_red(q):
                good.append(m)
                if len(good) > 2: break
        if not good or len(good) > 2: continue
        code = pos.to_code()
        if code in seen: continue
        seen.add(code)
        sol = good[0]
        res.append({'code': code, 'move': mkmove(sol), 'name': square_name(sol[0]) + '-' + square_name(sol[1]), 'alts': len(good)})
        print('  defense', len(res), f'{time.time()-t0:.0f}s', file=sys.stderr)
    print(f'defense: {len(res)} за {tries}, {time.time()-t0:.0f}с', file=sys.stderr)
    return res

if __name__ == '__main__':
    what, n, budget = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    if what == 'win': out = gen_kind('win', n, 51, budget)
    elif what == 'fork': out = gen_kind('fork', n, 52, budget)
    elif what == 'defense': out = gen_defense(n, 53, budget)
    json.dump(out, open(f'/tmp/gen4/{what}.json', 'w'))
