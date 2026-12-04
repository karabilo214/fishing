"""Check the source artifact and actual public nginx routing in isolation."""
from pathlib import Path
import hashlib
import http.client
import re
import subprocess
import tempfile
import time
import json

from sources import LANGUAGES, render_sources

ROOT = Path(__file__).resolve().parents[2]
page = (ROOT / 'public-site/privacy.html').read_text()
source = (ROOT / 'docs/privacy-policy.md').read_bytes()
assert f'content="{hashlib.sha256(source).hexdigest()}"' in page, 'Rebuild the policy from its source'
assert '[confirmed' not in page
assert len(re.findall(r'<h2 id=', page)) == 15
for provider in ['Google Sign-In', 'Google Maps Platform', 'Geoapify', 'OpenFreeMap', 'MET Norway',
                 'Finnish Meteorological Institute', 'NASA POWER', 'GBIF', 'OpenAI', 'Anthropic', 'Sentry']:
    assert provider in page, provider
assert '<script' not in page and 'https://fonts.' not in page
deletion = (ROOT / 'public-site/delete-account.html').read_text()
deletion_sha = hashlib.sha256((ROOT / 'docs/account-deletion.md').read_bytes()).hexdigest()
assert f'content="{deletion_sha}"' in deletion
assert len(re.findall(r'<h2 id=', deletion)) == 3
assert 'mailto:support@fishtactix.com' in deletion
assert '<form' not in deletion and '<script' not in deletion
terms = (ROOT / 'public-site/terms.html').read_text()
terms_sha = hashlib.sha256((ROOT / 'docs/terms-of-use.md').read_bytes()).hexdigest()
assert f'content="{terms_sha}"' in terms, 'Rebuild the terms from their source'
assert len(re.findall(r'<h2 id=', terms)) == 10
assert 'FishTactix does not guarantee bites, a catch, or the capture of any fish.' in terms
assert 'it does not purchase or guarantee a fishing result.' in terms
assert 'Nothing in these terms excludes or limits mandatory consumer rights' in terms
assert '<script' not in terms and '<form' not in terms and '[confirmed' not in terms
source_register = json.loads((ROOT / 'mobile/assets/legal/data_sources.json').read_text())
assert len(source_register['sections']) == 5
source_entries = [entry for section in source_register['sections'] for entry in section['entries']]
assert len({entry['id'] for entry in source_entries}) == len(source_entries)
assert not {'openfreemap', 'server-software', 'globathy', 'astronomy-methods', 'mobile-software', 'openai', 'sentry', 'google-sign-in', 'usgs', 'research-register', 'anthropic'} & {entry['id'] for entry in source_entries}
for language in LANGUAGES:
    suffix = '' if language == 'en' else '-' + language
    document = (ROOT / 'public-site' / f'sources{suffix}.html').read_text()
    assert document == render_sources(ROOT, language), 'Rebuild sources pages from the shared asset'
    assert f'<html lang="{language}">' in document
    assert '<script' not in document and '<form' not in document
    assert 'https://fonts.' not in document
    for entry in source_entries:
        assert f'id="{entry["id"]}"' in document
    for anchor in re.findall(r'href="#([^"]+)"', document):
        assert f'id="{anchor}"' in document

for language in LANGUAGES:
    suffix = '' if language == 'en' else '-' + language
    document = (ROOT / 'public-site' / f'software-licences{suffix}.html').read_text()
    assert document == render_sources(ROOT, language, software=True)
    assert 'id="mobile-software"' in document and 'id="server-software"' in document

for anchor in re.findall(r'href="#([^"]+)"', page):
    assert f'id="{anchor}"' in page, anchor

with tempfile.TemporaryDirectory(prefix='fishtactix-public-check-') as folder:
    config = (ROOT / 'infrastructure/docker/web/default.conf.template').read_text()
    config = config.replace('${API_HOST}', 'api.example.test').replace('${ADMIN_HOST}', 'admin.example.test')
    # Deterministic closed upstream for the private-query logging regression.
    config = config.replace('set $php_upstream app:9000;', 'set $php_upstream 127.0.0.1:9;')
    target = Path(folder) / 'default.conf'
    target.write_text(config)
    container = subprocess.check_output([
        'docker', 'run', '--rm', '-d', '-p', '127.0.0.1::80',
        '-v', f'{target}:/etc/nginx/conf.d/default.conf:ro',
        '-v', f'{ROOT / "public-site"}:/usr/share/nginx/public-site:ro',
        'nginx:stable-alpine',
    ], text=True).strip()
    try:
        port = subprocess.check_output(['docker', 'port', container, '80/tcp'], text=True).strip().rsplit(':', 1)[1]
        def get(path, host='fishtactix.com'):
            conn = http.client.HTTPConnection('127.0.0.1', int(port), timeout=5)
            conn.request('GET', path, headers={'Host': host})
            response = conn.getresponse()
            result = response.status, dict(response.getheaders()), response.read()
            conn.close()
            return result
        for attempt in range(50):
            try:
                status, headers, body = get('/privacy')
                break
            except (OSError, http.client.HTTPException):
                if attempt == 49: raise
                time.sleep(.1)
        assert status == 200 and body.decode() == page
        assert headers['Content-Type'].startswith('text/html')
        assert headers['X-Frame-Options'] == 'DENY'
        assert headers['X-Content-Type-Options'] == 'nosniff'
        assert headers['Referrer-Policy'] == 'no-referrer'
        assert "default-src 'none'" in headers['Content-Security-Policy']
        assert 'Set-Cookie' not in headers
        assert get('/delete-account')[2].decode() == deletion
        assert get('/delete-account/')[0] == 301
        terms_status, terms_headers, terms_body = get('/terms')
        assert terms_status == 200 and terms_body.decode() == terms
        assert terms_headers['Content-Type'].startswith('text/html')
        assert 'Set-Cookie' not in terms_headers
        redirect_status, redirect_headers, _ = get('/terms/')
        assert redirect_status == 301
        assert redirect_headers['Location'] == '/terms', 'Preserve HTTPS behind the TLS proxy'
        for language in LANGUAGES:
            suffix = '' if language == 'en' else '/' + language
            expected = render_sources(ROOT, language)
            source_status, source_headers, source_body = get('/sources' + suffix)
            assert source_status == 200 and source_body.decode() == expected
            assert source_headers['Content-Type'].startswith('text/html')
            assert 'Set-Cookie' not in source_headers
            assert "default-src 'none'" in source_headers['Content-Security-Policy']
            code, redirect, _ = get('/sources' + suffix + '/')
            assert code == 301 and redirect['Location'] == '/sources' + suffix
        for language in LANGUAGES:
            suffix = '' if language == 'en' else '/' + language
            status, headers, body = get('/software-licences' + suffix)
            assert status == 200 and body.decode() == render_sources(ROOT, language, software=True)
            assert 'Set-Cookie' not in headers
            code, redirect, _ = get('/software-licences' + suffix + '/')
            assert code == 301 and redirect['Location'] == '/software-licences' + suffix
        for asset in ['privacy.css', 'sources.css', 'fishtactix-logo.png', 'favicon.png']:
            assert get('/assets/' + asset)[0] == 200
        for path in ['/', '/privacy.html', '/terms.html', '/sources.html', '/sources-ru.html', '/sources/fr', '/api/v1/me', '/assets/absent.png']:
            assert get(path)[0] == 404, path
        assert get('/privacy/')[0] == 301
        try:
            get('/privacy', 'untrusted.example')
        except http.client.RemoteDisconnected:
            pass
        else:
            raise AssertionError('Unknown host must be rejected')
        # A failing upstream must not echo private API query parameters in nginx logs.
        private_marker = 'private-selected-point-canary'
        assert get('/api/v1/recommendations?selected_point[latitude]=61.123456&marker=' + private_marker, 'api.example.test')[0] == 502
        logs = subprocess.check_output(['docker', 'logs', container], stderr=subprocess.STDOUT, text=True)
        assert private_marker not in logs and '61.123456' not in logs, 'Private API query leaked into nginx logs'
        print('Policy source, content, assets, security headers, nginx routing and private API logs passed')
    finally:
        subprocess.run(['docker', 'stop', container], check=True, stdout=subprocess.DEVNULL)
