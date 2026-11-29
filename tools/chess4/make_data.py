# Собирает lib/plugins/chess4/puzzles4_data.dart из найденных задач.
# Сначала: python3 gen.py m1ffa 40 120; python3 gen.py m1teams 25 120; python3 gen_double.py 420 7; python3 gen.py team2 14 400;
# python3 gen_more.py win 25 200; python3 gen_more.py fork 25 400; python3 gen_more.py defense 20 500
import json, sys

src = sys.argv[1] if len(sys.argv) > 1 else '/tmp/gen4'
out = sys.argv[2] if len(sys.argv) > 2 else 'lib/plugins/chess4/puzzles4_data.dart'

def load(name):
    return json.load(open(f'{src}/{name}.json'))

groups = [
    ('mate1', 'm1', sorted(load('m1ffa'), key=lambda x: x.get('checks', 0))),
    ('mate1Teams', 't1', sorted(load('m1teams'), key=lambda x: x.get('checks', 0))),
    ('doubleMate', 'dm', sorted(load('double2'), key=lambda x: x.get('checks', 0))),
    ('team2', 't2', load('team2')),
    ('winPiece', 'wp', load('win')),
    ('fork', 'fk', load('fork')),
    ('defense', 'df', load('defense')),
]
lines = [
    '// Сгенерировано tools/chess4/make_data.py — не править руками.',
    '// Каждая задача проверена тестом test/plugins/chess4_test.dart.',
    '',
    'enum PuzzleKind4 { mate1, mate1Teams, doubleMate, team2, winPiece, fork, defense }',
    '',
    'class Puzzle4 {',
    '  const Puzzle4(this.id, this.kind, this.code, this.solution, {this.reply = 0});',
    '  final String id;',
    '  final PuzzleKind4 kind;',
    '',
    '  /// Позиция (код WC4POS), ходят красные.',
    '  final String code;',
    '',
    '  /// Ход-решение (первый ход для «мата в 2»; для «защиты» — один из спасающих).',
    '  final int solution;',
    '',
    '  /// Пример ответа синих (для «мата в 2»).',
    '  final int reply;',
    '}',
    '',
    'const puzzles4 = <Puzzle4>[',
]
for kind, prefix, items in groups:
    for i, p in enumerate(items):
        extra = f", reply: {p['reply']}" if 'reply' in p else ''
        lines.append(f"  Puzzle4('{prefix}-{i + 1:02d}', PuzzleKind4.{kind}, '{p['code']}', {p['move']}{extra}),")
lines.append('];')
open(out, 'w').write('\n'.join(lines) + '\n')
print(sum(len(g[2]) for g in groups), 'задач')
