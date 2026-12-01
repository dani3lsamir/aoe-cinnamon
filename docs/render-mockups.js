// Render docs/mockup.html to PNG with Playwright (Chromium).
//   node docs/render-mockups.js
// Writes: docs/preview.png (1920×1080), docs/preview-popups.png (1920×1080),
//         docs/preview-bar@2x.png (the bar alone, at twice the size).
const path = require('path');
const { chromium } = require('playwright');

(async () => {
    const file = 'file://' + path.join(__dirname, 'mockup.html');
    const browser = await chromium.launch();

    const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 1 });
    await page.goto(file);
    await page.screenshot({ path: path.join(__dirname, 'preview.png') });
    await page.goto(file + '?popups=1');
    await page.screenshot({ path: path.join(__dirname, 'preview-popups.png') });

    const hi = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 2 });
    await hi.goto(file);
    await hi.screenshot({ path: path.join(__dirname, 'preview-bar@2x.png'), clip: { x: 0, y: 0, width: 1920, height: 27 } });

    // Report where the clock sits, to confirm it is centred on the screen.
    const box = await page.locator('#clock').boundingBox();
    console.log(`clock centre: ${Math.round(box.x + box.width / 2)} px of 1920`);
    await browser.close();
})();
