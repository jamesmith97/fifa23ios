"""A made-up chat room that answers as the real one does (fifa23/chat/Chat.m). Usage: chat_server.py <port>"""
import http.server, json, struct, sys, time, urllib.parse, zlib
now = int(time.time() * 1000)
def message(text, name, **more):
    messages.append({'id': len(messages) + 1, 'name': name, 'text': text, 'at': now - 600000 + len(messages) * 60000, 'image': None, 'dev': 0, 'file': None, 'file_name': None,
                     'file_size': None, 'reply_to': None, 'reply_name': None, 'reply_text': '', **more})
messages = []
message('สวัสดีครับ มีใครเล่น PES อยู่มั้ย', 'ต้น')
message('เล่นอยู่ครับ', 'บอล', reply_to=1, reply_name='ต้น', reply_text='สวัสดีครับ มีใครเล่น PES อยู่มั้ย')
message('อัปเดตใหม่มาแล้วนะครับ ลองโหลดไปเล่นกันได้เลย', 'JPCPhone', dev=1)
message('What a goal! Anyone up for a match tonight?', 'Leo', image=1)
message('ไฟล์ตั้งค่าของผม', 'มายด์', file=1, file_name='settings.txt', file_size=2048)
message('ขอบคุณครับ เดี๋ยวลองดู ข้อความนี้ยาวหน่อยเพื่อดูว่าตัดบรรทัดถูกไหมเวลาหน้าต่างแคบอยู่ข้างภาพเกม', 'ต้น')
def picture(w=320, h=180):
    rows = b''.join(b'\0' + bytes(v for x in range(w) for v in (30, 90 + 60 * ((x // 32) % 2), 50)) for _ in range(h))
    def part(kind, data): return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    return b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + part(b'IDAT', zlib.compress(rows)) + part(b'IEND', b'')
class Handler(http.server.BaseHTTPRequestHandler):
    def answer(self, body, kind='application/json'):
        if not isinstance(body, bytes): body = json.dumps(body).encode()
        self.send_response(200); self.send_header('content-type', kind); self.send_header('content-length', str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        url = urllib.parse.urlparse(self.path); q = dict(urllib.parse.parse_qsl(url.query))
        if url.path == '/chat/img': return self.answer(picture(), 'image/png')
        out = {'messages': [m for m in messages if m['id'] > int(q.get('after', 0))], 'online': 7}
        if 'from' in q: out.update(reactions=[{'message': 3, 'emoji': '👍', 'n': 4}, {'message': 3, 'emoji': '❤️', 'n': 2}], mine=[{'message': 3, 'emoji': '👍'}], hidden=[], own=[m['id'] for m in messages if m.get('mine')],
                                 edits=[{k: m[k] for k in ('id', 'text', 'edited')} for m in messages if m.get('edited')])
        self.answer(out)
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['content-length'])))
        if self.path == '/chat': message(body['text'], body['name'], at=int(time.time() * 1000), mine=1)
        if self.path == '/chat/edit': messages[body['id'] - 1].update(text=body['text'], edited=int(time.time() * 1000))
        self.answer({'ok': len(body.get('device', body.get('id', ''))) == 32, 'online': 7})
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), Handler).serve_forever()
