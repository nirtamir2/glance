"""Run with uv run --with playwright python tests/site.py and Chrome installed."""
from pathlib import Path
from playwright.sync_api import sync_playwright

root = Path('site').resolve()
Path('build').mkdir(exist_ok=True)


def local_file(route):
    path = root / (route.request.url.split('/')[-1] or 'index.html')
    if path.name != 'demo.mp3':
        return route.fulfill(path=str(path))
    # Mirror byte-range delivery in production. Chrome treats a generic
    # intercepted response as a non-seekable stream.
    data = path.read_bytes()
    headers = {'Accept-Ranges': 'bytes', 'Content-Type': 'audio/mpeg'}
    requested = route.request.headers.get('range')
    if not requested:
        return route.fulfill(headers=headers, body=data)
    start, end = requested.removeprefix('bytes=').split('-')
    first, last = int(start), min(len(data)-1, int(end or len(data)-1))
    headers['Content-Range'] = f'bytes {first}-{last}/{len(data)}'
    route.fulfill(status=206, headers=headers, body=data[first:last+1])


with sync_playwright() as pw:
    browser = pw.chromium.launch(channel='chrome', headless=True)
    page = browser.new_page(viewport={'width': 1200, 'height': 900}, reduced_motion='reduce')
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.route("https://glance.test/**", local_file)
    page.goto('https://glance.test/')
    assert page.locator('audio').evaluate('a => a.paused')
    stage = page.locator('.stage')
    assert stage.evaluate('e => !e.getAnimations({subtree:true}).length')
    page.locator('.download').hover()
    assert page.locator('.download').evaluate('e => getComputedStyle(e).transform') == 'none'
    for width in [1200, 390, 320, 540, 650, 820, 840, 841, 880, 960, 980, 1440]:
        page.set_viewport_size({'width': width, 'height': 900})
        page.locator('[data-place=notch]').click()
        page.evaluate('window.scrollTo(0,0)')
        if width in [1200, 390, 320, 841]:
            page.screenshot(path=f'build/site-{width}.png', full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth'), width
        base = page.locator('.base').bounding_box()
        assert 0 <= base['x'] and base['x'] + base['width'] <= width, width
        assert page.evaluate("""() => {
            const head = document.querySelector('.crown'), panel = document.querySelector('.captions')
            const a = head.getBoundingClientRect(), b = panel.getBoundingClientRect()
            const items = document.querySelectorAll('.bar div')
            return a.bottom >= b.top && Math.abs(a.x - b.x) < 1 && Math.abs(a.right - b.right) < 1 &&
              getComputedStyle(head).backgroundColor === 'rgb(0, 0, 0)' &&
              getComputedStyle(panel).backgroundColor === 'rgb(0, 0, 0)' &&
              items[0].getBoundingClientRect().right < a.left &&
              items[1].getBoundingClientRect().left > a.right
        }"""), width
        for mode in ['top', 'float', 'bottom', 'notch']:
            page.locator(f'[data-place={mode}]').click()
            assert page.locator('#screen').get_attribute('data-mode') == mode
            assert page.evaluate("""() => {
                const rect = s => document.querySelector(s).getBoundingClientRect()
                const screen = rect('#screen'), box = rect('.captions')
                return box.x >= screen.x && box.right <= screen.right && box.top >= screen.top &&
                       box.bottom <= screen.bottom && box.bottom < rect('.switches').top &&
                       !document.querySelector('.captions').getAnimations().length
            }"""), (width, mode)
        page.locator('#toggle').click()
        assert not page.locator('#he').is_visible()
        assert page.locator('#pair').inner_text() == 'EN'
        page.locator('#toggle').click()
        assert page.locator('#he').is_visible()
    # The complete computer should fit on a short laptop. Freeze the intro
    # to inspect its layers without relying on the speed of the test runner.
    page.set_viewport_size({'width': 1280, 'height': 720})
    page.emulate_media(reduced_motion="no-preference")
    page.reload(wait_until='domcontentloaded')
    assert stage.evaluate("""e => {
        const animations = e.getAnimations({subtree:true})
        animations.forEach(a => a.pause())
        return ['unfold','signal-in','meet','readable'].every(name =>
            animations.some(a => a.animationName === name))
    }""")
    base = page.locator('.base').bounding_box()
    assert base['y'] + base['height'] <= 720
    assert page.locator('audio').evaluate('a => a.paused')
    page.locator('#toggle').press('Enter')
    assert stage.evaluate('e => !e.getAnimations({subtree:true}).length')
    assert page.locator('#en').evaluate('e => getComputedStyle(e).opacity') == '1'
    page.locator('#toggle').press('Enter')
    page.set_viewport_size({'width': 1440, 'height': 900})
    # A correction changes only the affected word, even in the middle.
    assert page.evaluate("""() => {
        const line = document.querySelector('#en'), initial = line.textContent
        updateWords(line, 'We need 5 more chairs.', false)
        const [first, , , , last] = line.children
        updateWords(line, 'We need 50 more chairs.', true)
        const changed = line.querySelectorAll('.incoming')
        const ok = line.textContent === 'We need 50 more chairs.' &&
          first === line.firstElementChild && last === line.lastElementChild &&
          changed.length === 1 && changed[0].textContent.trim() === '50' &&
          getComputedStyle(changed[0]).animationDuration === '0.16s'
        updateWords(line, initial, false)
        return ok
    }""")
    page.locator('[data-place=bottom]').click()
    assert page.locator('.captions').evaluate('e => e.getAnimations().map(a=>[a.transitionProperty,a.effect.getTiming().duration])') == [['transform',250]]
    page.locator('[data-place=float]').press('Enter')
    assert page.locator('.captions').evaluate('e => e.getAnimations().length') == 0
    x = page.locator('.captions').bounding_box()['x']
    page.locator('.captions').press('ArrowLeft')
    assert page.locator('.captions').bounding_box()['x'] < x
    page.locator('.captions').hover()
    page.mouse.down()
    page.mouse.move(100, 160)
    page.mouse.up()
    assert page.locator('.captions').bounding_box()['x'] < x - 20
    page.locator('[data-place=bottom]').press('Enter')
    page.evaluate("""() => {
        window.trace = []
        new MutationObserver(() => {
            const line = document.querySelector('#en')
            const he = document.querySelector('#he')
            window.trace.push([line.textContent, he.textContent,
              [...line.children].map(node => node.style.animationDelay),
              [...he.children].every(node => getComputedStyle(node).animationDelay === '0s')])
        }).observe(document.querySelector('.captions'), {childList:true,subtree:true})
    }""")
    page.locator('.try').click()
    page.wait_for_function('document.querySelector("audio").currentTime > 1.36', timeout=5000)
    page.locator('.play').click()
    assert page.locator('#demo').evaluate('a=>a.paused')
    assert page.locator('.incoming').count() == 0
    assert page.evaluate("""trace.some(([text,,delay]) => text === 'Could we move the meeting' &&
        delay[0] === '0ms' && delay[1] === '32ms' && delay[2] === '64ms')""")
    slider = page.locator('#seek').bounding_box()
    y = slider['y'] + slider['height']/2
    page.mouse.move(slider['x'] + 10, y)
    page.mouse.down()
    page.mouse.move(slider['x'] + slider['width'] * .64, y, steps=6)
    page.mouse.up()
    page.wait_for_function('document.querySelector("#he").textContent.includes("נוספת")', timeout=3000)
    assert page.locator('#demo').evaluate('a=>a.paused')
    assert page.locator('.incoming').count() == 0
    page.locator('#seek').press('End')
    page.wait_for_function('document.querySelector("#he").textContent.includes("בבוקר")', timeout=3000)
    page.locator('#seek').press('Home')
    page.wait_for_function('document.querySelector("#en").textContent.includes("Listening")', timeout=3000)
    assert page.locator('#demo').evaluate('a=>a.paused')
    page.locator('.play').click()
    page.wait_for_function('document.querySelector("#he").textContent.includes("חמישי")', timeout=5000)
    page.wait_for_function('document.querySelector("audio").ended', timeout=10000)
    assert page.evaluate("""trace.some(([text]) => text === 'I have another one.') &&
                            trace.some(([text,he,,same]) => text === 'I have another call.' &&
                              he === 'יש לי שיחה נוספת.' && same)""")
    assert page.locator('#he').inner_text() == "ביום רביעי בבוקר."
    assert page.locator('.play span').text_content() == 'Replay demo'
    page.locator('.play').click()
    page.wait_for_function('document.querySelector("audio").currentTime < 1')
    page.locator('.play').click()
    page.locator('[data-place=notch]').press('Enter')
    page.locator('#seek').press('Home')
    page.locator('.play').click()
    page.wait_for_function('document.querySelector(".signal").style.scale !== ""')
    page.wait_for_function('!document.querySelector(".opening")')
    assert page.locator('.meter path').first.evaluate('e => e.style.transform')
    page.emulate_media(reduced_motion="reduce")
    page.wait_for_function('!document.querySelector(".signal").style.scale')
    page.wait_for_function('document.querySelector("audio").currentTime > 1.1')
    assert page.locator('.incoming').count() == 0
    assert not page.locator('.meter path').first.evaluate('e => e.style.transform')
    page.locator('.play').click()
    assert not errors, errors
    browser.close()
    print("Responsive layout, 4 positions, reveal, interruption, reduced motion, playback and replay passed.")
