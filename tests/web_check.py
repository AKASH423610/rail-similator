"""Loads the web build in Chromium, starts a drive and checks it moves. Usage: web_check.py <url> <outdir>"""
import sys
from playwright.sync_api import sync_playwright
url, out = sys.argv[1], sys.argv[2]
with sync_playwright() as p:
    b = p.chromium.launch(args=['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'])
    pg = b.new_page(viewport={'width': 1280, 'height': 720})
    logs = []
    pg.on('console', lambda m: logs.append(m.type + ': ' + m.text))
    pg.on('pageerror', lambda e: logs.append('pageerror: ' + str(e)))
    pg.goto(url); pg.wait_for_timeout(20000)
    pg.screenshot(path=out + '/web_menu.png')
    pg.mouse.click(1068, 631); pg.wait_for_timeout(15000)      # START DRIVING
    pg.keyboard.press('p'); pg.keyboard.press('t'); pg.wait_for_timeout(30000)   # autopilot, time x4
    pg.screenshot(path=out + '/web_drive.png')
    print('\n'.join(logs[:20]))
    b.close()
