#!/usr/bin/env python3
"""Rend le plugin usb_serial compatible avec Gradle / AGP récents (jcenter retiré,
namespace obligatoire). À lancer après `flutter pub get`, avant `flutter build apk`."""
import json, os, re, sys, urllib.parse

cfg = json.load(open('.dart_tool/package_config.json'))
racine = None
for p in cfg['packages']:
    if p['name'] == 'usb_serial':
        uri = p['rootUri']
        racine = urllib.parse.unquote(urllib.parse.urlparse(uri).path) if uri.startswith('file:') else os.path.normpath(os.path.join('.dart_tool', uri))
if not racine:
    sys.exit('usb_serial absent')
if os.name == 'nt' and racine.startswith('/'):
    racine = racine[1:]
gradle = os.path.join(racine, 'android', 'build.gradle')
manifest = os.path.join(racine, 'android', 'src', 'main', 'AndroidManifest.xml')
s = open(gradle, encoding='utf-8').read()
s = s.replace('jcenter()', 'mavenCentral()')
s = re.sub(r'compileSdkVersion\s+\d+', 'compileSdkVersion 36', s)
s = re.sub(r'minSdkVersion\s+\d+', 'minSdkVersion 21', s)
i = s.find('buildscript')
if i >= 0:
    j = s.find('{', i)
    d, k = 0, j
    while True:
        if s[k] == '{':
            d += 1
        elif s[k] == '}':
            d -= 1
            if d == 0:
                break
        k += 1
    s = s[:i] + s[k + 1:]
m = open(manifest, encoding='utf-8').read()
pk = re.search(r'package="([^"]+)"', m)
if 'namespace' not in s:
    nom = pk.group(1) if pk else 'com.hoho.android.usbserial'
    mm = re.search(r'^android\s*\{', s, re.M)
    s = s[:mm.end()] + "\n    namespace '%s'" % nom + s[mm.end():]
if pk:
    m = re.sub(r'\s*package="[^"]+"', '', m, count=1)
    open(manifest, 'w', encoding='utf-8').write(m)
open(gradle, 'w', encoding='utf-8').write(s)
print(s)
