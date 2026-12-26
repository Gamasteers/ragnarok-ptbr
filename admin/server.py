import re
#!/usr/bin/env python3
# Painel do servidor Ragnarok do Gabriel: rates, drops de itens, bots e reiniciar.
# So biblioteca padrao. Fala com o Docker pelo socket e guarda tudo no volume /cfg.
import json, os, re, socket, http.client, threading, time, urllib.request, urllib.parse
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

CFG = os.environ.get('CFG_DIR', '/cfg')
GAME = os.environ.get('GAME_CONTAINER', 'ragnarok-server')
BOT_PREFIX = os.environ.get('BOT_PREFIX', 'ragnarok-bot-')
COMMIT = os.environ.get('RATHENA_COMMIT', '1c3305835acb7387463b9e1395c2b58082bc8a1b')
PORT = int(os.environ.get('PORT', '8765'))
HERE = os.path.dirname(os.path.abspath(__file__))
BOTS = ['Lyra', 'Kael', 'Tavi', 'Selene', 'Irene', 'Bruno', 'Clint']

# ---------- rates: /cfg/rates.env (lido pelo servidor do jogo ao iniciar) ----------
RATE_DEFAULTS = {
    'RATE_EXP': 1000, 'RATE_JOB': 1000, 'RATE_DROP': 1000, 'RATE_CARD': 2000,
    'RATE_BOSS': 1000, 'RATE_BOSS_CARD': 1000, 'RATE_MVP': 1000, 'BOSS_DELAY': 25,
}
RATE_LIMITS = {k: (0, 100000) for k in RATE_DEFAULTS}
RATE_LIMITS['BOSS_DELAY'] = (1, 1000)

def rates_path(): return os.path.join(CFG, 'rates.env')

def read_rates():
    r = dict(RATE_DEFAULTS)
    try:
        for line in open(rates_path()):
            m = re.match(r'^([A-Z_]+)=(\d+)\s*$', line)
            if m and m.group(1) in r: r[m.group(1)] = int(m.group(2))
    except FileNotFoundError:
        pass
    return r

def write_rates(data):
    r = read_rates()
    for k, v in data.items():
        if k not in RATE_DEFAULTS: continue
        v = int(v); lo, hi = RATE_LIMITS[k]
        if not lo <= v <= hi: raise ValueError('%s fora do limite (%d a %d)' % (k, lo, hi))
        r[k] = v
    tmp = rates_path() + '.tmp'
    with open(tmp, 'w') as f:
        for k in RATE_DEFAULTS: f.write('%s=%d\n' % (k, r[k]))
    os.replace(tmp, rates_path())
    return r

# ---------- bancos de itens/monstros (do GitHub, em cache) ----------
DB = {'items': [], 'mobs': [], 'ready': False, 'erro': ''}

def fetch(path):
    url = 'https://raw.githubusercontent.com/rathena/rathena/%s/%s' % (COMMIT, path)
    return urllib.request.urlopen(url, timeout=60).read().decode('utf-8', 'replace')

def parse_db(text):
    out, cur = [], {}
    for line in text.split('\n'):
        m = re.match(r'^  - Id: (\d+)', line)
        if m:
            if cur.get('id') and cur.get('aegis'): out.append(cur)
            cur = {'id': int(m.group(1))}; continue
        m = re.match(r'^    AegisName: (\S+)', line)
        if m and cur: cur['aegis'] = m.group(1).strip('"\''); continue
        m = re.match(r'^    Name: (.+)$', line)
        if m and cur: cur['name'] = m.group(1).strip().strip('"\'')
    if cur.get('id') and cur.get('aegis'): out.append(cur)
    for c in out: c.setdefault('name', c['aegis'])
    return out

def load_db():
    cache = os.path.join(CFG, 'db_cache.json')
    try:
        d = json.load(open(cache))
        DB['items'], DB['mobs'], DB['ready'] = d['items'], d['mobs'], True
        return
    except Exception:
        pass
    for tries in range(5):
        try:
            items = []
            for f in ('item_db_equip', 'item_db_etc', 'item_db_usable'):
                items += parse_db(fetch('db/re/%s.yml' % f))
            mobs = parse_db(fetch('db/re/mob_db.yml'))
            DB['items'], DB['mobs'], DB['ready'], DB['erro'] = items, mobs, True, ''
            json.dump({'items': items, 'mobs': mobs}, open(cache, 'w'))
            return
        except Exception as e:
            DB['erro'] = str(e)
            time.sleep(10)

def search(kind, q):
    q = q.strip().lower()
    if len(q) < 2: return []
    res = []
    for e in DB[kind]:
        if q in e['name'].lower() or q in e['aegis'].lower() or q == str(e['id']):
            res.append(e)
            if len(res) >= 25: break
    return res

# ---------- drops: /cfg/mob_item_ratio.yml ----------
def ratio_json(): return os.path.join(CFG, 'mob_item_ratio.json')
def ratio_yml(): return os.path.join(CFG, 'mob_item_ratio.yml')

def read_ratios():
    try: return json.load(open(ratio_json()))
    except Exception: return []

def write_ratios(lst):
    clean = []
    for e in lst:
        aegis = str(e.get('aegis', '')).strip()
        if not re.match(r'^[A-Za-z0-9_]+$', aegis): raise ValueError('item invalido')
        ratio = int(e.get('ratio'))
        if not 0 <= ratio <= 1000000: raise ValueError('multiplicador fora do limite')
        mobs = [m for m in e.get('mobs', []) if re.match(r'^[A-Za-z0-9_]+$', str(m.get('aegis', '')))]
        clean.append({'aegis': aegis, 'name': str(e.get('name', aegis))[:60], 'ratio': ratio,
                      'mobs': [{'aegis': m['aegis'], 'name': str(m.get('name', m['aegis']))[:60]} for m in mobs]})
    out = ['Header:', '  Type: MOB_ITEM_RATIO_DB', '  Version: 1', '', 'Body:']
    for e in clean:
        out += ['  - Item: ' + e['aegis'], '    Ratio: %d' % e['ratio']]
        if e['mobs']:
            out.append('    List:')
            out += ['      %s: true' % m['aegis'] for m in e['mobs']]
    with open(ratio_yml() + '.tmp', 'w') as f: f.write('\n'.join(out) + '\n')
    os.replace(ratio_yml() + '.tmp', ratio_yml())
    json.dump(clean, open(ratio_json(), 'w'), ensure_ascii=False)
    return clean

# ---------- comportamentos dos bots: /cfg/bots.cfg ----------
FLAGS = [
    ('falas',    'Falas e emotes aleatorios'),
    ('dificil',  'Fugir de mapa dificil (2 mortes em 30 min)'),
    ('equip',    'Vestir e comprar o melhor equipamento nas lojas'),
    ('bis',      'Cacar onde dropa o melhor equipamento da classe (BIS)'),
    ('cartas',   'Encaixar cartas baratas nos equipamentos'),
    ('leilao',   'Postar itens/cartas no Leiloeiro'),
    ('grupo',    'Grupos entre os bots (lider cria, outros seguem)'),
    ('dono',     'Seguir o dono quando ele chama (@grupo)'),
    ('revive',   'Suporte ressuscita quem morreu'),
    ('folhas',   'Suporte anda com Folhas de Yggdrasil'),
    ('correio',  'Abrir o correio quando chega carta, a cada ~40 min e quando voce avisa por PM'),
    ('feedback', 'Avisar por PM se o item que voce deu serve'),
]
def cfg_path(): return os.path.join(CFG, 'bots.cfg')

def read_flags():
    f = {}
    try:
        for line in open(cfg_path()):
            m = re.match(r'^([A-Za-z]+\.)?([a-z]+)=([01])\s*$', line)
            if m: f[(m.group(1) or '').rstrip('.') + '|' + m.group(2)] = int(m.group(3))
    except FileNotFoundError: pass
    return f

def flags_view():
    f = read_flags()
    keys = [k for k, _ in FLAGS]
    return {'flags': [{'key': k, 'label': l} for k, l in FLAGS], 'bots': BOTS,
            'global': {k: f.get('|' + k, 1) for k in keys},
            'bot': {b: {k: f.get(b + '|' + k, -1) for k in keys} for b in BOTS}}   # -1 = segue o geral

def write_flags(data):
    keys = [k for k, _ in FLAGS]
    lines = []
    for k, v in (data.get('global') or {}).items():
        if k in keys: lines.append('%s=%d' % (k, 1 if int(v) else 0))
    for b, d in (data.get('bot') or {}).items():
        if b not in BOTS: continue
        for k, v in d.items():
            if k in keys and int(v) in (0, 1): lines.append('%s.%s=%d' % (b, k, int(v)))
    with open(cfg_path() + '.tmp', 'w') as fh: fh.write('\n'.join(lines) + '\n')
    os.replace(cfg_path() + '.tmp', cfg_path())

# ---------- docker ----------
class UnixConn(http.client.HTTPConnection):
    def __init__(self): super().__init__('localhost'); 
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX); self.sock.settimeout(120); self.sock.connect('/var/run/docker.sock')

def docker(method, path):
    c = UnixConn(); c.request(method, path); r = c.getresponse(); body = r.read(); c.close()
    return r.status, body

def docker_exec(container, cmd, env=None):
    h = {'Content-Type': 'application/json'}
    c = UnixConn(); c.request('POST', '/containers/%s/exec' % container, json.dumps({'AttachStdout': True, 'AttachStderr': True, 'Cmd': cmd, 'Env': env or []}), h)
    r = c.getresponse(); j = json.loads(r.read()); c.close()
    if 'Id' not in j: raise RuntimeError(str(j)[:200])
    c = UnixConn(); c.request('POST', '/exec/%s/start' % j['Id'], json.dumps({'Detach': False, 'Tty': False}), h)
    data = c.getresponse().read(); c.close()
    out, i = b'', 0                                   # quadros do docker: 8 bytes de cabecalho + conteudo
    while i + 8 <= len(data):
        n = int.from_bytes(data[i + 4:i + 8], 'big'); out += data[i + 8:i + 8 + n]; i += 8 + n
    return out.decode('utf-8', 'replace')

def sql(query):
    return docker_exec(os.environ.get('DB_CONTAINER', 'ragnarok-db'),
        ['sh', '-c', 'mariadb -u ragnarok -p"$MARIADB_PASSWORD" ragnarok -N -B -e "$Q"'], ['Q=' + query])

def valid_name(n):
    n = str(n or '').strip()
    if not re.match(r'^[A-Za-z0-9_\- ]{1,23}$', n): raise ValueError('nome de personagem invalido')
    return n

def cash_balance(name):
    name = valid_name(name)
    out = sql("SELECT (SELECT COUNT(*) FROM `char` WHERE name='%s'), IFNULL((SELECT value FROM acc_reg_num WHERE account_id=(SELECT account_id FROM `char` WHERE name='%s' LIMIT 1) AND `key`='#CASHPOINTS' AND `index`=0),0)" % (name, name)).strip().split()
    if len(out) < 2 or out[0] == '0': raise ValueError('personagem nao encontrado')
    return int(out[1])

def cash_give(name, amount):
    name = valid_name(name); amount = int(amount)
    if not -1000000 <= amount <= 1000000 or amount == 0: raise ValueError('quantidade invalida')
    cash_balance(name)
    sql("CREATE TABLE IF NOT EXISTS ptbr_cash_queue (id INT AUTO_INCREMENT PRIMARY KEY, char_name VARCHAR(30) NOT NULL, amount INT NOT NULL, done TINYINT NOT NULL DEFAULT 0, created TIMESTAMP DEFAULT CURRENT_TIMESTAMP)")
    sql("INSERT INTO ptbr_cash_queue (char_name, amount) VALUES ('%s', %d)" % (name, amount))
    return True

def zeny_bots(amount):
    amount = int(amount)
    if not 1 <= amount <= 10000000: raise ValueError('quantidade invalida')
    nomes = ','.join("'%s'" % valid_name(b) for b in BOTS)
    if sql("SELECT COUNT(*) FROM `char` WHERE online=1 AND name IN (%s)" % nomes).strip() != '0':
        raise ValueError('pare os bots antes: personagem online sobrescreve o zeny')
    sql("UPDATE `char` SET zeny = zeny + %d WHERE name IN (%s)" % (amount, nomes))
    return True

def buy_bots(pedido):
    # compra de equipamento pros bots parados: cobra o preco de NPC e ja deixa vestido
    plano = []
    for bot, itens in (pedido or {}).items():
        if bot not in BOTS: raise ValueError('so bots')
        itens = [(int(i), int(pos), int(preco)) for i, pos, preco in itens]
        if any(not 500 < i < 30000 or not 0 < pos < 1024 or preco < 0 for i, pos, preco in itens): raise ValueError('item invalido')
        row = sql("SELECT char_id, zeny, online FROM `char` WHERE name='%s'" % valid_name(bot)).split()
        cid, zeny, online = int(row[0]), int(row[1]), int(row[2])
        total = sum(p for _, _, p in itens)
        if online: raise ValueError('pare os bots antes: ' + bot)
        if zeny < total: raise ValueError('zeny insuficiente: ' + bot)
        plano.append((cid, itens, total))
    for cid, itens, total in plano:
        q = ['START TRANSACTION']
        for i, pos, _ in itens:
            q.append("UPDATE inventory SET equip=0 WHERE char_id=%d AND (equip & %d)<>0" % (cid, pos))
        for i, pos, _ in itens:
            q.append("INSERT INTO inventory (char_id, nameid, amount, equip, identify) VALUES (%d, %d, 1, %d, 1)" % (cid, i, pos))
        q.append("UPDATE `char` SET zeny = zeny - %d WHERE char_id=%d" % (total, cid))
        q.append('COMMIT')
        sql('; '.join(q))
    return {b: sum(int(x[2]) for x in it) for b, it in pedido.items()}

def quest_skip(name, quest):
    # vence o cronometro de uma quest ativa; o personagem tem que estar fora do jogo (senao o save sobrescreve)
    n = valid_name(name); q = int(quest)
    row = sql("SELECT char_id, online FROM `char` WHERE name='%s'" % n).split()
    if not row: raise ValueError('personagem nao existe')
    if row[1] != '0': raise ValueError('saia do personagem antes')
    sql("UPDATE quest SET `time`=UNIX_TIMESTAMP()-60 WHERE char_id=%d AND quest_id=%d AND state='1' AND `time`>0" % (int(row[0]), q))

def containers():
    st, body = docker('GET', '/containers/json?all=1')
    out = {}
    for c in json.loads(body):
        for n in c['Names']:
            out[n.lstrip('/')] = {'state': c['State'], 'status': c['Status'], 'image': c['Image']}
    return out

def status_view():
    cs = containers()
    g = cs.get(GAME, {})
    return {'game': g, 'bots': {b: cs.get(BOT_PREFIX + b.lower(), {}) for b in BOTS}}

def act(target, action):
    if action not in ('restart', 'start', 'stop'): raise ValueError('acao invalida')
    if target == 'game': names = [GAME]
    elif target == 'bots': names = [BOT_PREFIX + b.lower() for b in BOTS]
    elif target in BOTS: names = [BOT_PREFIX + target.lower()]
    else: raise ValueError('alvo invalido')
    if target == 'game' and action != 'restart': raise ValueError('so reiniciar')
    for n in names:
        st, body = docker('POST', '/containers/%s/%s?t=20' % (n, action))
        if st not in (204, 304): raise RuntimeError('%s: %s' % (n, body.decode('utf-8', 'replace')[:200]))
    return True

# ---------- http ----------
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send_json(self, obj, code=200):
        b = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code); self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        u = urllib.parse.urlparse(self.path); q = urllib.parse.parse_qs(u.query)
        try:
            if u.path in ('/', '/index.html'):
                b = open(os.path.join(HERE, 'index.html'), 'rb').read()
                self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8')
                self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
            elif u.path == '/api/rates': self.send_json({'rates': read_rates(), 'defaults': RATE_DEFAULTS})
            elif u.path == '/api/ratios': self.send_json({'ratios': read_ratios(), 'ready': DB['ready'], 'erro': DB['erro']})
            elif u.path == '/api/search':
                kind = 'mobs' if q.get('kind', [''])[0] == 'mob' else 'items'
                self.send_json({'ready': DB['ready'], 'erro': DB['erro'], 'results': search(kind, q.get('q', [''])[0])})
            elif u.path == '/api/cash': self.send_json({'balance': cash_balance(q.get('name', [''])[0])})
            elif u.path == '/api/flags': self.send_json(flags_view())
            elif u.path == '/api/char':
                out = sql("SELECT name,class,base_level,job_level,str,agi,vit,`int`,dex,luk,status_point,skill_point FROM `char` ORDER BY name")
                self.send_json({'rows': [l.split('\t') for l in out.strip().split('\n') if l]})
            elif u.path == '/api/equip':
                out = sql("SELECT c.name,c.class,c.base_level,c.job_level,i.nameid,'',i.refine,i.equip,i.card0 FROM `char` c LEFT JOIN inventory i ON i.char_id=c.char_id AND i.equip>0 ORDER BY c.name,i.equip")
                self.send_json({'rows': [l.split('\t') for l in out.strip().split('\n') if l]})
            elif u.path == '/api/zeny':
                out = sql("SELECT name,zeny FROM `char` ORDER BY name")
                self.send_json({'rows': [l.split('\t') for l in out.strip().split('\n') if l]})
            elif u.path == '/api/inventory':
                n = q.get('name', [''])[0]
                if not valid_name(n): raise ValueError('param')
                out = sql("SELECT nameid,amount,equip FROM inventory WHERE char_id=(SELECT char_id FROM `char` WHERE name='%s') ORDER BY nameid" % n)
                self.send_json({'rows': [l.split('\t') for l in out.strip().split('\n') if l]})
            elif u.path == '/api/skills':
                n = valid_name(q.get('name', [''])[0])
                out = sql("SELECT id,lv,flag FROM skill WHERE char_id=(SELECT char_id FROM `char` WHERE name='%s') ORDER BY id" % n)
                self.send_json({'rows': [l.split('\t') for l in out.strip().split('\n') if l]})
            elif u.path == '/api/vars':
                n = q.get('name', [''])[0]; pre = q.get('prefix', [''])[0]
                if not valid_name(n) or not re.fullmatch(r'[A-Za-z0-9_#]{1,30}', pre or 'x'): raise ValueError('param')
                out = sql("SELECT `key`,`index`,value FROM char_reg_num WHERE char_id=(SELECT char_id FROM `char` WHERE name='%s') AND `key` LIKE '%s%%' ORDER BY `key`" % (n, pre))
                q2 = sql("SELECT quest_id,state FROM quest WHERE char_id=(SELECT char_id FROM `char` WHERE name='%s') ORDER BY quest_id" % n)
                self.send_json({'vars': [l.split('\t') for l in out.strip().split('\n') if l], 'quests': [l.split('\t') for l in q2.strip().split('\n') if l]})
            elif u.path == '/api/status': self.send_json(status_view())
            else: self.send_json({'erro': 'nao encontrado'}, 404)
        except Exception as e: self.send_json({'erro': str(e)}, 500)
    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        try:
            data = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0)) or 0) or b'{}')
            if u.path == '/api/rates': self.send_json({'rates': write_rates(data)})
            elif u.path == '/api/ratios': self.send_json({'ratios': write_ratios(data.get('ratios', []))})
            elif u.path == '/api/flags': write_flags(data); self.send_json(flags_view())
            elif u.path == '/api/cash': cash_give(data.get('name'), data.get('amount')); self.send_json({'ok': True})
            elif u.path == '/api/zeny': zeny_bots(data.get('amount')); self.send_json({'ok': True})
            elif u.path == '/api/buy': self.send_json({'ok': True, 'gasto': buy_bots(data.get('pedido'))})
            elif u.path == '/api/quest_skip': quest_skip(data.get('name'), data.get('quest')); self.send_json({'ok': True})
            elif u.path == '/api/act': act(data.get('target'), data.get('action')); self.send_json({'ok': True})
            else: self.send_json({'erro': 'nao encontrado'}, 404)
        except Exception as e: self.send_json({'erro': str(e)}, 400)

if __name__ == '__main__':
    os.makedirs(CFG, exist_ok=True)
    threading.Thread(target=load_db, daemon=True).start()
    print('Painel em http://0.0.0.0:%d' % PORT, flush=True)
    ThreadingHTTPServer(('0.0.0.0', PORT), H).serve_forever()
