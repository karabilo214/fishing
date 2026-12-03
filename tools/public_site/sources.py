"""Render the public source register from the same asset used offline."""
import hashlib
import html
import json
from pathlib import Path
from urllib.parse import urlsplit

LANGUAGES = {'en': 'English', 'ru': 'Русский', 'uk': 'Українська', 'de': 'Deutsch'}
TITLES = {
    'en': 'Data sources and licences', 'ru': 'Источники данных и лицензии',
    'uk': 'Джерела даних і ліцензії', 'de': 'Datenquellen und Lizenzen',
}
LABELS = {
    'en': ('Updated', 'On this page', 'Skip to content', 'Language'),
    'ru': ('Обновлено', 'На этой странице', 'К содержимому', 'Язык'),
    'uk': ('Оновлено', 'На цій сторінці', 'До вмісту', 'Мова'),
    'de': ('Aktualisiert', 'Auf dieser Seite', 'Zum Inhalt', 'Sprache'),
}


def render_sources(root: Path, language: str = 'en', *, software: bool = False) -> str:
    if language not in LANGUAGES:
        raise ValueError('Unsupported language')
    raw = (root / ('tools/public_site/software_licences.json' if software else 'mobile/assets/legal/data_sources.json')).read_bytes()
    route = '/software-licences' if software else '/sources'
    data = json.loads(raw)
    escape = html.escape
    updated, contents_label, skip, language_label = LABELS[language]
    software_titles = {'en': 'Software licences', 'ru': 'Лицензии компонентов', 'uk': 'Ліцензії компонентів', 'de': 'Softwarelizenzen'}
    title = software_titles[language] if software else TITLES[language]
    other_route = '/sources' if software else '/software-licences'
    other_title = TITLES[language] if software else software_titles[language]
    other_link = other_route + ('' if language == 'en' else '/' + language)
    url = 'https://fishtactix.com' + route + ('' if language == 'en' else '/' + language)
    languages = ' '.join(
        f'<a href="{route}{suffix}" lang="{code}" hreflang="{code}"'
        + (' aria-current="page"' if code == language else '') + f'>{name}</a>'
        for code, name in LANGUAGES.items()
        for suffix in ['' if code == 'en' else '/' + code]
    )
    contents = []
    sections = []
    ids = set()
    for section in data['sections']:
        section_id = section['id']
        if section_id in ids:
            raise ValueError('Duplicate section ID')
        ids.add(section_id)
        heading = escape(section['title'][language])
        contents.append(f'<li><a href="#{escape(section_id)}">{heading}</a></li>')
        entries = []
        for entry in section['entries']:
            links = []
            for link in entry['links']:
                parsed = urlsplit(link['url'])
                if parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password:
                    raise ValueError('Expected a public HTTPS link')
                links.append(f'<a href="{escape(link["url"], quote=True)}" rel="noopener noreferrer">{escape(link["label"])}</a>')
            entries.append(
                f'<section class="source-entry" id="{escape(entry["id"])}">'
                f'<h3>{escape(entry["name"])}</h3>'
                f'<p>{escape(entry["description"][language])}</p>'
                f'<p class="source-status">{escape(entry["status"][language])}</p>'
                f'<ul class="source-links">' + ''.join(f'<li>{link}</li>' for link in links) + '</ul></section>'
            )
        sections.append(f'<h2 id="{escape(section_id)}">{heading}</h2>' + '\n'.join(entries))
    alternates = '\n'.join(
        f'<link rel="alternate" hreflang="{code}" href="https://fishtactix.com{route}{suffix}">'
        for code in LANGUAGES for suffix in ['' if code == 'en' else '/' + code]
    )
    return f'''<!doctype html>
<html lang="{language}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="{escape(title)} — FishTactix">
<meta name="theme-color" content="#0B1F2A">
<meta name="sources-sha256" content="{hashlib.sha256(raw).hexdigest()}">
<title>{escape(title)} — FishTactix</title>
<link rel="canonical" href="{url}">
{alternates}
<link rel="icon" href="/assets/favicon.png" type="image/png">
<link rel="stylesheet" href="/assets/privacy.css">
<link rel="stylesheet" href="/assets/sources.css">
</head>
<body>
<a class="skip-link" href="#sources">{skip}</a>
<header class="site-header"><div class="container"><a href="/sources" aria-label="FishTactix"><img src="/assets/fishtactix-logo.png" width="300" height="100" alt="FishTactix"></a><span>Fishing Assistant</span></div></header>
<div class="hero"><div class="container"><p class="eyebrow">FishTactix</p><h1>{escape(title)}</h1><p>{escape(data['introduction'][language])}</p></div></div>
<div class="container"><nav class="languages" aria-label="{language_label}">{languages}<a href="{other_link}">{escape(other_title)}</a></nav></div>
<main class="container layout">
<nav aria-label="{contents_label}"><h2>{contents_label}</h2><ol>{''.join(contents)}</ol></nav>
<article id="sources" tabindex="-1"><p>{updated}: <time datetime="{escape(data['updated_at'])}">{escape(data['updated_at'])}</time></p>{''.join(sections)}</article>
</main>
<footer><div class="container"><strong>FishTactix</strong><a href="/sources">Sources &amp; licences</a><a href="/terms">Terms of Use</a><a href="/privacy">Privacy Policy</a><a href="/delete-account">Account Deletion</a></div></footer>
</body>
</html>
'''
