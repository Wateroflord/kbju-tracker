import sys, json, base64
sys.path.insert(0,'/tmp/gen4')
from rules4 import *
def decode(code):
    raw = code[len('WC4POS:'):]
    raw += '=' * (-len(raw) % 4)
    j = json.loads(base64.urlsafe_b64decode(raw))
    p = Pos(j['m']); p.turn = j['t']
    b = j['b']; s = 0; k = 0
    def skip():
        nonlocal s
        while s < N*N and not VALID[s]: s += 1
    while k < len(b):
        if b[k].isdigit():
            n = 0
            while k < len(b) and b[k].isdigit(): n = n*10+int(b[k]); k += 1
            for _ in range(n): skip(); s += 1
            continue
        skip(); p.put(s, 'rbygx'.index(b[k]), '.PNBRQKW'.index(b[k+1])); s += 1; k += 2
    return p
def draw(p):
    for r in range(13, -1, -1):
        line = ''
        for c in range(14):
            s = sq(r, c)
            if not VALID[s]: line += '   '
            elif p.type[s] == 0: line += ' . '
            else: line += ' ' + 'rbygx'[p.owner[s]] + '.PNBRQKW'[p.type[s]]
        print(f'{r+1:2d}' + line)
    print('   ' + ''.join(f' {ch} ' for ch in 'abcdefghijklmn'))
if __name__ == '__main__':
    d = json.load(open(sys.argv[1]))
    for x in d[:int(sys.argv[2])]:
        p = decode(x['code']); draw(p); print(x)
