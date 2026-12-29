"""Package the same offline data and service endpoints as the iOS app."""
import json
import os
import re
import shutil
from pathlib import Path

target = Path("build/assets")
target.mkdir(parents=True, exist_ok=True)
geodata = json.loads(Path('geodata.lock.json').read_text())
for entry in geodata['files']:
    shutil.copy(Path('build/geodata') / entry['name'], target / entry['name'])
(target / 'geodata.json').write_text(json.dumps(geodata))
(target / 'GEODATA-NOTICE.txt').write_text('Routing datasets: Loyalsoldier/v2ray-rules-dat, release ' + geodata['release'] + '\nSource and corresponding build scripts: ' + geodata['source'] + '\nSource revision: 049bec03da07839e96c9b061f7b51547bd713ee9\nSee GEODATA-LICENSE.txt for the accompanying GPL-3.0 license.\n')
app = Path("../ios/App")
routes = json.loads((app / "Jeton.json").read_text())
(target / "routes.json").write_text(json.dumps({k: routes[k] for k in ("domains", "ips")} | {"version": 1, "enabled": False}))
rows = re.findall(r'"([01]+)"', (app / "AtlasGrid.swift").read_text())
assert len(rows) > 20
(target / "atlas.txt").write_text("\n".join(rows))
for fn in app.glob("*NOTICE*"):
    shutil.copy(fn, target)
cabinet = Path("../packages/NovaCore/Sources/NovaCore/Cabinet.swift").read_text()
home = re.search(r'home = URL\(string: "(https://[^"]+)"', cabinet).group(1).rstrip("/")
cdn = os.environ.get("NOVA_TELEGRAM_CDN", "").strip().split("|")[-1]
assert re.fullmatch(r"[a-zA-Z0-9.-]+", cdn), "Missing Telegram directory"
(target / "config.json").write_text(json.dumps({"home": home, "directory": "https://" + cdn + "/nova-telegram/v1/server.json"}))
