"""Minimal GitHub release API client; never log authentication headers."""
import json
import os
import urllib.error
import urllib.request

REPO = 'bitlap/iAssets'
API = f'https://api.github.com/repos/{REPO}'


def api(path, method='GET', data=None, raw=False):
    url = path if path.startswith('https://') else API + path
    headers = {'Authorization': f'Bearer {os.environ["GH_TOKEN"]}',
               'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28'}
    if raw:
        headers['Content-Type'] = 'application/octet-stream'
    elif data is not None:
        headers['Content-Type'] = 'application/json'
        data = json.dumps(data).encode()
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=180) as response:
            body = response.read()
            return json.loads(body) if body else None
    except urllib.error.HTTPError as error:
        if method == 'GET' and error.code == 404:
            return None
        raise RuntimeError(f'GitHub {method} failed: HTTP {error.code}') from None


def releases(call=api):
    result, page = [], 1
    while True:
        items = call(f'/releases?per_page=100&page={page}')
        result.extend(items)
        if len(items) < 100:
            return result
        page += 1
