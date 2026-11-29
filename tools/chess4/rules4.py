# Порт правил шахмат на четверых из rules.dart (без рокировки) — для генерации задач.
import json, base64, random

N = 14
EMPTY, PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING, QUEEN1 = range(8)
DEAD = 4
FFA, TEAMS = 0, 1

def on_board(r, c):
    return 0 <= r < N and 0 <= c < N and not ((r < 3 or r > 10) and (c < 3 or c > 10))

def sq(r, c): return r * N + c
def row(s): return s // N
def col(s): return s % N

VALID = [on_board(row(s), col(s)) for s in range(N * N)]
ROOK_D = [(1, 0), (-1, 0), (0, 1), (0, -1)]
BISH_D = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
KN = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
PFWD = [(1, 0), (0, 1), (-1, 0), (0, -1)]
PCAP = [[(1, -1), (1, 1)], [(1, 1), (-1, 1)], [(-1, -1), (-1, 1)], [(1, -1), (-1, -1)]]

RAYS = []
KNIGHTS = []
KINGS = []
for s in range(N * N):
    r, c = row(s), col(s)
    rr = []
    for dr, dc in ROOK_D + BISH_D:
        ray = []
        if VALID[s]:
            y, x = r + dr, c + dc
            while on_board(y, x):
                ray.append(sq(y, x)); y += dr; x += dc
        rr.append(ray)
    RAYS.append(rr)
    KNIGHTS.append([sq(r + a, c + b) for a, b in KN if VALID[s] and on_board(r + a, c + b)])
    KINGS.append([sq(r + a, c + b) for a, b in ROOK_D + BISH_D if VALID[s] and on_board(r + a, c + b)])

def rank_for(p, s):
    return [row(s), col(s), N - 1 - row(s), N - 1 - col(s)][p]

def team(p): return p & 1

class Pos:
    def __init__(self, mode):
        self.mode = mode
        self.type = [0] * (N * N)
        self.owner = [0] * (N * N)
        self.turn = 0
        self.out = [False] * 4

    def copy(self):
        p = Pos(self.mode)
        p.type = self.type[:]; p.owner = self.owner[:]; p.turn = self.turn; p.out = self.out[:]
        return p

    def put(self, s, o, t):
        self.type[s] = t; self.owner[s] = o

    def king_sq(self, p):
        for s in range(N * N):
            if self.type[s] == KING and self.owner[s] == p: return s
        return -1

    def enemies(self, a, b):
        return a != b and not (self.mode == TEAMS and team(a) == team(b))

    def attackers_of(self, p):
        m = 0
        for q in range(4):
            if not self.out[q] and self.enemies(p, q): m |= 1 << q
        return m

    def _att(self, t, mask):
        o = self.owner[t]
        return o < 4 and (mask >> o) & 1 == 1

    def attacked(self, s, mask):
        if mask == 0: return False
        T = self.type
        for t in KNIGHTS[s]:
            if T[t] == KNIGHT and self._att(t, mask): return True
        for t in KINGS[s]:
            if T[t] == KING and self._att(t, mask): return True
        rays = RAYS[s]
        for d in range(8):
            for t in rays[d]:
                ty = T[t]
                if ty == EMPTY: continue
                if self._att(t, mask):
                    if d < 4 and ty in (ROOK, QUEEN, QUEEN1): return True
                    if d >= 4 and ty in (BISHOP, QUEEN, QUEEN1): return True
                break
        r, c = row(s), col(s)
        for q in range(4):
            if (mask >> q) & 1 == 0: continue
            for dr, dc in PCAP[q]:
                y, x = r - dr, c - dc
                if not on_board(y, x): continue
                t = sq(y, x)
                if T[t] == PAWN and self.owner[t] == q: return True
        return False

    def in_check(self, p):
        k = self.king_sq(p)
        return k >= 0 and not self.out[p] and self.attacked(k, self.attackers_of(p))

    def can_take(self, p, t):
        ty = self.type[t]
        if ty == EMPTY: return False
        o = self.owner[t]
        if o == DEAD: return True
        if not self.enemies(p, o): return False
        return ty != KING

    def promo_rank(self): return 7 if self.mode == FFA else 10

    def pseudo(self, p):
        out = []
        pr = self.promo_rank()
        T = self.type
        for s in range(N * N):
            if self.owner[s] != p or T[s] == EMPTY: continue
            ty = T[s]
            if ty == PAWN:
                r, c = row(s), col(s)
                fr, fc = PFWD[p]
                def add(to):
                    if rank_for(p, to) == pr:
                        if self.mode == FFA: out.append((s, to, QUEEN1))
                        else:
                            for x in (QUEEN, KNIGHT, ROOK, BISHOP): out.append((s, to, x))
                    else: out.append((s, to, 0))
                y, x = r + fr, c + fc
                if on_board(y, x) and T[sq(y, x)] == EMPTY:
                    add(sq(y, x))
                    if rank_for(p, s) == 1:
                        y2, x2 = y + fr, x + fc
                        if on_board(y2, x2) and T[sq(y2, x2)] == EMPTY: out.append((s, sq(y2, x2), 0))
                for dr, dc in PCAP[p]:
                    y, x = r + dr, c + dc
                    if not on_board(y, x): continue
                    t = sq(y, x)
                    if self.can_take(p, t): add(t)
            elif ty == KNIGHT or ty == KING:
                for t in (KNIGHTS[s] if ty == KNIGHT else KINGS[s]):
                    if T[t] == EMPTY or self.can_take(p, t): out.append((s, t, 0))
            else:
                d0 = 4 if ty == BISHOP else 0
                d1 = 4 if ty == ROOK else 8
                for d in range(d0, d1):
                    for t in RAYS[s][d]:
                        if T[t] == EMPTY:
                            out.append((s, t, 0)); continue
                        if self.can_take(p, t): out.append((s, t, 0))
                        break
        return out

    def made(self, m):
        f, t, pr = m
        q = self.copy()
        o = q.owner[f]
        q.type[t] = pr if pr else q.type[f]
        q.owner[t] = o
        q.type[f] = EMPTY; q.owner[f] = 0
        return q

    def legal(self, p=None):
        p = self.turn if p is None else p
        if self.out[p]: return []
        res = []
        for m in self.pseudo(p):
            q = q2 = self.made(m)
            k = q.king_sq(p)
            if k < 0 or not q.attacked(k, q.attackers_of(p)): res.append(m)
        return res

    def has_legal(self, p):
        if self.out[p]: return False
        for m in self.pseudo(p):
            q = self.made(m)
            k = q.king_sq(p)
            if k < 0 or not q.attacked(k, q.attackers_of(p)): return True
        return False

    def next_alive(self, p):
        for i in range(1, 5):
            q = (p + i) % 4
            if not self.out[q]: return q
        return p

    def eliminate(self, p):
        self.out[p] = True
        for s in range(N * N):
            if self.type[s] != EMPTY and self.owner[s] == p: self.owner[s] = DEAD

    def to_code(self):
        b = []
        run = 0
        for s in range(N * N):
            if not VALID[s]: continue
            if self.type[s] == EMPTY:
                run += 1; continue
            if run: b.append(str(run)); run = 0
            b.append('rbygx'[self.owner[s]] + '.PNBRQKW'[self.type[s]])
        if run: b.append(str(run))
        j = {'m': self.mode, 'v': 0, 't': self.turn, 'o': [p for p in range(4) if self.out[p]], 'p': [0, 0, 0, 0], 'c': 0, 'b': ''.join(b)}
        return 'WC4POS:' + base64.urlsafe_b64encode(json.dumps(j, separators=(',', ':')).encode()).decode().rstrip('=')

def mkmove(m):
    f, t, pr = m
    return f | t << 8 | pr << 16

def square_name(s): return 'abcdefghijklmn'[col(s)] + str(row(s) + 1)

def after_move_mates(pos, mover, m):
    """Сколько игроков получают мат сразу после хода (как Game4._settle)."""
    q = pos.made(m)
    n = 0
    p = q.next_alive(mover)
    guard = 0
    while guard < 3:
        guard += 1
        if q.has_legal(p): break
        if not q.in_check(p):
            return n, q, 'stalemate'
        if pos.mode == TEAMS:
            return 1, q, 'win'
        n += 1
        q.eliminate(p)
        if sum(1 for o in q.out if not o) <= 1: break
        p = q.next_alive(p)
    return n, q, ''

VALUE = [0, 100, 300, 400, 500, 900, 0, 900]
CAP_POINTS = [0, 1, 3, 5, 5, 9, 0, 1]

def attacks_from(pos, s):
    """Клетки, которые бьёт фигура на s (как Pos.attacksFrom в rules.dart)."""
    t, o = pos.type[s], pos.owner[s]
    out = set()
    if t == EMPTY or o >= 4: return out
    if t == PAWN:
        r, c = row(s), col(s)
        for dr, dc in PCAP[o]:
            if on_board(r + dr, c + dc): out.add(sq(r + dr, c + dc))
    elif t == KNIGHT:
        out.update(KNIGHTS[s])
    elif t == KING:
        out.update(KINGS[s])
    else:
        d0 = 4 if t == BISHOP else 0
        d1 = 4 if t == ROOK else 8
        for d in range(d0, d1):
            for x in RAYS[s][d]:
                out.add(x)
                if pos.type[x] != EMPTY: break
    return out

def wins_piece(pos, m):
    f, t, pr = m
    if pr: return False
    vt, vo = pos.type[t], pos.owner[t]
    if vt in (EMPTY, KING) or vo == DEAD or CAP_POINTS[vt] < 3: return False
    p = pos.owner[f]
    q = pos.made(m)
    return not q.attacked(t, q.attackers_of(p))

def fork_good(pos, m):
    f, t, pr = m
    if pr or pos.type[t] != EMPTY: return False
    p = pos.owner[f]
    q = pos.made(m)
    if q.attacked(t, q.attackers_of(p)): return False
    mine = q.type[t]
    by = {}
    for x in attacks_from(q, t):
        o = q.owner[x]
        if q.type[x] == EMPTY or o >= 4 or not q.enemies(p, o) or q.out[o]: continue
        if q.type[x] != KING and VALUE[q.type[x]] < 300: continue
        by.setdefault(o, []).append(x)
    for o, xs in by.items():
        if len(xs) < 2: continue
        nonking = [x for x in xs if q.type[x] != KING]
        if not nonking: continue
        ok = all(VALUE[q.type[x]] > VALUE[mine] or not q.attacked(x, 1 << o) for x in nonking)
        if ok: return True
    return False
