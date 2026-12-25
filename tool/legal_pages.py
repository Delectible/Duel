#!/usr/bin/env python3
"""Rebuilds web/terms and web/privacy from docs/TERMS.md and docs/PRIVACY.md.

Run from the repo root after changing either: python3 tool/legal_pages.py
The pages are plain HTML (one script: the old address forwards), served by the site before the app.
"""
import html
import os
import re

HEAD = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>%s</title>
<meta name="description" content="%s">
<link rel="icon" href="/favicon.png">
<link rel="stylesheet" href="/legal.css">
<script src="/moved.js"></script>
</head>
<body>
<main>
<a class="brand" href="/">Duel</a>
"""
NAV = """<nav><a href="/terms">Terms of use</a><a href="/privacy">Privacy policy</a><a href="/delete">Delete your data</a><a href="/support">Support</a><a href="/about/">About Duel</a><a href="/">Play Duel</a></nav>
</main>
</body>
</html>
"""
PAGES = {
    'terms': ('docs/TERMS.md', 'Duel: Terms of Use', 'The rules for playing Duel.'),
    'privacy': ('docs/PRIVACY.md', 'Duel: Privacy Policy', 'What Duel keeps about you, and why.'),
}


def inline(t):
    t = html.escape(t, quote=False)
    t = re.sub(r'\*\*(.+?)\*\*', r'<b>\1</b>', t)
    t = re.sub(r'&lt;(https?://[^&]+)&gt;', r'<a href="\1">\1</a>', t)
    t = re.sub(r'\[(.+?)\]\((.+?)\)', r'<a href="\2">\1</a>', t)
    t = re.sub(r'(?<![\w*])_(.+?)_(?![\w*])', r'<span class="note">\1</span>', t)
    return re.sub(r'`(.+?)`', r'<code>\1</code>', t)


def md(src):
    out, para, items, table = [], [], None, []

    def flush():
        nonlocal para, items, table
        if para:
            out.append('<p>' + inline(' '.join(para)) + '</p>')
            para = []
        if items:
            out.append('<ul>' + ''.join('<li>' + inline(' '.join(i)) + '</li>' for i in items) + '</ul>')
            items = None
        if table:
            rows = [[c.strip() for c in r.strip().strip('|').split('|')]
                    for r in table if not re.match(r'^\s*\|[\s:|-]+\|\s*$', r)]
            out.append('<table><tr>' + ''.join('<th>' + inline(c) + '</th>' for c in rows[0]) + '</tr>'
                       + ''.join('<tr>' + ''.join('<td>' + inline(c) + '</td>' for c in r) + '</tr>'
                                 for r in rows[1:]) + '</table>')
            table = []

    src = re.sub(r'<!--.*?-->', '', src, flags=re.S)
    for line in src.split('\n'):
        if line.startswith('|'):
            if not table:
                flush()
            table.append(line)
            continue
        if table:
            flush()
        if not line.strip():
            flush()
            continue
        m = re.match(r'(#+) (.*)', line)
        if m:
            flush()
            n = min(len(m.group(1)), 3)
            out.append('<h%d>%s</h%d>' % (n, inline(m.group(2)), n))
        elif line.startswith('- '):
            if para:
                flush()
            items = (items or []) + [[line[2:]]]
        elif items and line.startswith('  '):
            items[-1].append(line.strip())
        else:
            if items:
                flush()
            para.append(line.strip())
    flush()
    return '\n'.join(out)


for name, (src, title, desc) in PAGES.items():
    os.makedirs('web/' + name, exist_ok=True)
    body = md(open(src).read())
    for page in ('privacy', 'delete', 'terms', 'support'):
        body = body.replace('<a href="https://duel.dingodigital.app/%s">https://duel.dingodigital.app/%s</a>' % (page, page),
                            '<a href="/%s">the %s page</a>' % (page, page))
    with open('web/%s/index.html' % name, 'w') as f:
        f.write(HEAD % (title, desc) + body + '\n' + NAV)
