# Validates real-time dashboard JSON files against the Azure Data Explorer / Fabric dashboard schema (version 60).
# Usage: python validate_dashboard_schema.py <dashboard.json> [...]
import json
import pathlib
import sys
import urllib.request

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

BASE = 'https://dataexplorer.azure.com/static/d/schema/60/'
CACHE = pathlib.Path(__file__).with_name('schema60')
CACHE.mkdir(exist_ok=True)


def load(name):
    path = CACHE / name
    if not path.exists():
        with urllib.request.urlopen(BASE + name, timeout=60) as response:
            path.write_bytes(response.read())
    return json.loads(path.read_text(encoding='utf-8'))


names = ['dashboard.json', 'tile.json', 'parameter.json', 'query.json', 'page.json', 'baseQuery.json', 'dataSource.json']
resources = []
for name in names:
    try:
        document = load(name)
    except Exception as error:  # some sub-schemas may not exist
        print(f'(skipped {name}: {error})')
        continue
    resource = Resource.from_contents(document)
    resources += [(name, resource), (BASE + name, resource), ('/static/d/schema/60/' + name, resource)]
registry = Registry().with_resources(resources)
validator = Draft202012Validator(load('dashboard.json'), registry=registry)

exit_code = 0
for file in sys.argv[1:]:
    dashboard = json.loads(pathlib.Path(file).read_text(encoding='utf-8'))
    errors = sorted(validator.iter_errors(dashboard), key=lambda e: list(e.absolute_path))
    print(f'{file}: {len(errors)} schema error(s)')
    for error in errors[:25]:
        print('   ', '/'.join(str(p) for p in error.absolute_path), '->', error.message[:300])
    exit_code |= 1 if errors else 0
sys.exit(exit_code)
