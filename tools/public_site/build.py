"""Render public legal pages using the project's CommonMark renderer."""
from pathlib import Path
import hashlib
import re
import subprocess

from sources import LANGUAGES, render_sources

ROOT = Path(__file__).resolve().parents[2]
def render(source_path, target, title, description):
    source = (ROOT / source_path).read_text()
    source_sha = hashlib.sha256(source.encode()).hexdigest()
    source = source.split('# ' + title + ' — FishTactix\n', 1)[1].strip()
    if '[confirmed' in source:
        raise ValueError('Unresolved policy placeholders')
    renderer = "require 'vendor/autoload.php'; echo Illuminate\\Support\\Str::markdown(stream_get_contents(STDIN), ['html_input'=>'strip', 'allow_unsafe_links'=>false]);"
    result = subprocess.run(
        ['docker', 'compose', '-f', str(ROOT / 'infrastructure/docker/compose.yaml'),
         'exec', '-T', 'app', 'php', '-r', renderer],
        input=source, text=True, capture_output=True, check=True,
    )
    contents = []
    def heading(match):
        title = match.group(1)
        slug = re.sub(r'[^a-z0-9]+', '-', title.lower()).strip('-')
        contents.append(f'<li><a href="#{slug}">{title}</a></li>')
        return f'<h2 id="{slug}">{title}</h2>'
    body = re.sub(r'<h2>(.*?)</h2>', heading, result.stdout)
    page = '''<!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="description" content="PAGE_DESCRIPTION">
    <meta name="theme-color" content="#0B1F2A">
    <meta name="policy-source-sha256" content="SOURCE_SHA">
    <title>PAGE_TITLE — FishTactix</title>
    <link rel="canonical" href="PAGE_URL">
    <link rel="icon" href="/assets/favicon.png" type="image/png">
    <link rel="stylesheet" href="/assets/privacy.css">
    </head>
    <body>
    <a class="skip-link" href="#policy">Skip to content</a>
    <header class="site-header"><div class="container"><a href="/privacy" aria-label="FishTactix legal information"><img src="/assets/fishtactix-logo.png" width="300" height="100" alt="FishTactix"></a><span>Fishing Assistant</span></div></header>
    <div class="hero"><div class="container"><p class="eyebrow">Your information. Your choices.</p><h1>PAGE_TITLE</h1><p>PAGE_DESCRIPTION</p></div></div>
    <main class="container layout">
    <nav aria-label="Policy sections"><h2>On this page</h2><ol>CONTENTS</ol></nav>
    <article id="policy" tabindex="-1">BODY</article>
    </main>
    <footer><div class="container"><strong>FishTactix</strong><a href="/sources">Sources &amp; licences</a><a href="/terms">Terms of Use</a><a href="/privacy">Privacy Policy</a><a href="/delete-account">Account Deletion</a><a href="mailto:support@fishtactix.com">support@fishtactix.com</a></div></footer>
    </body>
    </html>
    '''.replace('CONTENTS', '\n'.join(contents)).replace('BODY', body).replace('SOURCE_SHA', source_sha)
    page = page.replace('PAGE_TITLE', title).replace('PAGE_DESCRIPTION', description).replace('PAGE_URL', 'https://fishtactix.com/' + target.removesuffix('.html'))
    page = '\n'.join(line.rstrip() for line in page.splitlines()).rstrip() + '\n'
    (ROOT / 'public-site' / target).write_text(page)
    print(f'Rendered {target}: {len(contents)} sections')

render('docs/privacy-policy.md', 'privacy.html', 'Privacy Policy',
       'How we handle information across FishTactix and its related services.')
render('docs/account-deletion.md', 'delete-account.html', 'Account Deletion',
       'How to request deletion of your FishTactix account and personal information.')
render('docs/terms-of-use.md', 'terms.html', 'Terms of Use',
       'Fishing analytics and recommendations. No guarantee of bites or catches.')

for language in LANGUAGES:
    suffix = "" if language == "en" else "-" + language
    (ROOT / "public-site" / f"sources{suffix}.html").write_text(render_sources(ROOT, language))

for language in LANGUAGES:
    suffix = "" if language == "en" else "-" + language
    (ROOT / "public-site" / f"software-licences{suffix}.html").write_text(render_sources(ROOT, language, software=True))
