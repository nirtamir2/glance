"""Run with uv run --with playwright python tests/site.py and Chrome installed."""
from pathlib import Path
from playwright.sync_api import sync_playwright

root = Path('site').resolve()
Path('build').mkdir(exist_ok=True)
with sync_playwright() as pw:
    browser = pw.chromium.launch(channel='chrome', headless=True)
    page = browser.new_page(viewport={'width': 1200, 'height': 900}, reduced_motion='reduce')
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.route("https://glance.test/**", lambda r: r.fulfill(
        path=str(root / (r.request.url.split('/')[-1] or 'index.html'))))
    page.goto('https://glance.test/')
    assert page.locator('audio').evaluate('a => a.paused')
    page.locator('.download').hover()
    assert page.locator('.download').evaluate('e => getComputedStyle(e).transform') == 'none'
    for width in [1200, 390, 320, 540, 650, 820, 840, 841, 880, 960, 980, 1440]:
        page.set_viewport_size({'width': width, 'height': 900})
        page.locator('[data-place=notch]').click()
        page.evaluate('window.scrollTo(0,0)')
        if width in [1200, 390, 320, 841]:
            page.screenshot(path=f'build/site-{width}.png', full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth'), width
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
        page.locator('#toggle').click()
        assert page.locator('#he').is_visible()
    page.emulate_media(reduced_motion="no-preference")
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
    page.locator('.try').click()
    page.wait_for_function('document.querySelector("audio").currentTime > 1', timeout=5000)
    page.locator('.play').click()
    assert page.locator('#demo').evaluate('a=>a.paused')
    page.locator('.play').click()
    page.wait_for_function('document.querySelector("#he").textContent.includes("חמישי")', timeout=5000)
    page.wait_for_function('document.querySelector("audio").ended', timeout=10000)
    assert page.locator('#he').inner_text() == "ביום רביעי בבוקר."
    assert page.locator('.play').inner_text() == 'Replay demo'
    page.locator('.play').click()
    page.wait_for_function('document.querySelector("audio").currentTime < 1')
    page.locator('.play').click()
    assert not errors, errors
    browser.close()
    print("12 viewport widths, 4 positions, input, motion preferences, playback and replay passed.")
