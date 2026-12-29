"""Fetch pinned routing data and its license; never execute downloaded content."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import sys
from pathlib import Path
import urllib.request

base = Path(__file__).resolve().parent
manifest = json.loads((base / 'geodata.lock.json').read_text())
folder = Path(sys.argv[1]) if len(sys.argv) > 1 else base / 'build/geodata'
folder.mkdir(parents=True, exist_ok=True)

def obtain(item):
    target = folder / item['name']
    if target.exists() and target.stat().st_size == item['size'] and hashlib.sha256(target.read_bytes()).hexdigest() == item['sha256']:
        return
    request = urllib.request.Request(item['url'], headers={'User-Agent':'NovaVPN-build'})
    with urllib.request.urlopen(request, timeout=90) as response:
        data = response.read(item['size'] + 1)
    if len(data) != item['size'] or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise RuntimeError('Routing asset integrity failure: ' + item['name'])
    temporary = target.with_suffix(target.suffix + '.tmp')
    temporary.write_bytes(data)
    temporary.replace(target)

with ThreadPoolExecutor(max_workers=3) as pool:
    list(pool.map(obtain, manifest['files']))
print('Pinned GeoIP/GeoSite and license verified')
