#!/usr/bin/env python
"""Local OpenAI-compatible /v1/audio/transcriptions server (faster-whisper)."""
import json
import os
import sys
import tempfile
import threading

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODEL_DIR = os.environ.get('WHISPER_MODEL_DIR',
                           'C:/Users/Risan-Yu/AppData/Local/whisper-models/small')
PORT = int(os.environ.get('TRANSCRIBE_PORT', '18080'))
LANGUAGE = os.environ.get('WHISPER_LANG', 'zh')

_model = None
_lock = threading.Lock()


def model():
    global _model
    with _lock:
        if _model is None:
            from faster_whisper import WhisperModel
            _model = WhisperModel(MODEL_DIR, device='cpu', compute_type='int8')
        return _model


def parse_multipart(body, content_type):
    marker = 'boundary='
    pos = content_type.find(marker)
    if pos < 0:
        return {}
    boundary = content_type[pos + len(marker):].strip().strip('"')
    parts = body.split(b'--' + boundary.encode())
    fields = {}
    for part in parts:
        if not part or part in (b'--\r\n', b'--'):
            continue
        head, _, data = part.partition(b'\r\n\r\n')
        headers = head.decode('utf-8', 'replace')
        name = None
        for line in headers.split('\r\n'):
            if line.lower().startswith('content-disposition:'):
                for token in line.split(';'):
                    token = token.strip()
                    if token.startswith('name='):
                        name = token[5:].strip('"')
        if not name:
            continue
        if data.endswith(b'\r\n'):
            data = data[:-2]
        fields[name] = data
    return fields


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, fmt, *args):
        sys.stderr.write('%s - %s\n' % (self.address_string(), fmt % args))

    def _json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith('/health'):
            self._json(200, {'status': 'ok', 'model': MODEL_DIR, 'language': LANGUAGE})
        else:
            self._json(404, {'error': 'not found'})

    def do_POST(self):
        if not self.path.startswith('/v1/audio/transcriptions'):
            self._json(404, {'error': 'not found'})
            return
        length = int(self.headers.get('Content-Length', '0'))
        body = self.rfile.read(length)
        fields = parse_multipart(body, self.headers.get('Content-Type', ''))
        audio = fields.get('file')
        if not audio:
            self._json(400, {'error': 'missing file'})
            return
        name = 'upload.bin'
        suffix = os.path.splitext(name)[1] or '.bin'
        fd, path = tempfile.mkstemp(suffix=suffix)
        try:
            with os.fdopen(fd, 'wb') as handle:
                handle.write(audio)
            segments, info = model().transcribe(path, language=LANGUAGE, vad_filter=True)
            text = ''.join(seg.text for seg in segments).strip()
            self._json(200, {'text': text, 'language': info.language})
        except Exception as error:  # noqa: BLE001
            self._json(500, {'error': str(error)})
        finally:
            try:
                os.remove(path)
            except OSError:
                pass


def main():
    print('loading model from', MODEL_DIR, flush=True)
    model()
    print('listening on 0.0.0.0:%d' % PORT, flush=True)
    ThreadingHTTPServer(('0.0.0.0', PORT), Handler).serve_forever()


if __name__ == '__main__':
    main()