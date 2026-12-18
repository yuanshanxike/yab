# Packs Resources/lucide.dat, the Lucide icons a space, a pinned tab or a
# folder can wear (LucideIcons.swift). From the lucide-static npm package,
# its unpacked folder the argument (https://www.npmjs.com/package/lucide-static):
#   curl -sSfLO https://registry.npmjs.org/lucide-static/-/lucide-static-<v>.tgz
#   tar -xzf lucide-static-<v>.tgz && python3 Resources/lucide-pack.py package
# Lucide is ISC, a handful of its icons MIT from Feather: both in
# THIRD_PARTY_NOTICES.md. A name never changes once it ships here: a mark is
# kept as "lucide:<name>", so an icon Lucide renames keeps its old name too.
# The first line is "#lucide <version>"; then an icon a line of its name, its
# words ("|" apart) and its drawing, the elements inside a 24-point <svg>
# stroked 2 with round caps (LucideIcons.svg), tab apart; raw deflate over
# the whole, as emoji.dat.
import json, os, sys, zlib
from xml.sax.saxutils import quoteattr

root = sys.argv[1]
version = json.load(open(os.path.join(root, 'package.json')))['version']
nodes = json.load(open(os.path.join(root, 'icon-nodes.json')))
tags = json.load(open(os.path.join(root, 'tags.json')))

def element(tag, attrs):
    parts = [tag]
    for key, value in attrs.items():
        if key == 'key':
            continue
        value = str(value).replace('currentColor', '#000')
        parts.append('%s=%s' % (key, quoteattr(value)))
    return '<' + ' '.join(parts) + '/>'

lines = ['#lucide ' + version]
for name in sorted(nodes):
    words = [w.strip().lower() for w in tags.get(name, []) if w.strip()]
    words = [w for w in dict.fromkeys(words) if '|' not in w and '\t' not in w]
    body = ''.join(element(tag, attrs) for tag, attrs in nodes[name])
    assert '\t' not in body and '\n' not in body, name
    lines.append(name + '\t' + '|'.join(words) + '\t' + body)
c = zlib.compressobj(9, zlib.DEFLATED, -15)
open('Resources/lucide.dat', 'wb').write(c.compress('\n'.join(lines).encode()) + c.flush())
print(len(lines) - 1, 'icons, lucide', version)
