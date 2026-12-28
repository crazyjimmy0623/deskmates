/* exported Symbols */
// The SF Symbols the Mac uses, drawn on a 24 grid for Windows: the island's card (isle.js and its
// elements, which add their own with kit.addIcons), the room window, and what the characters say
// (glyphs.js). Each takes the colour of the text around it (fill currentColor).
(function () {
  // gearshape.fill: eight rounded teeth around a hole.
  const GEAR = (() => {
    const pts = [];
    for (let i = 0; i < 8; i++) {
      const a = (i / 8) * Math.PI * 2;
      for (const [da, r] of [[-0.2, 7.4], [-0.13, 10.2], [0.13, 10.2], [0.2, 7.4]]) pts.push([12 + r * Math.cos(a + da), 12 + r * Math.sin(a + da)]);
    }
    return `M${pts.map((p) => p.map((v) => v.toFixed(2)).join(' ')).join('L')}Z M12 8.6a3.4 3.4 0 1 0 0 6.8a3.4 3.4 0 1 0 0-6.8Z`;
  })();
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const batteryIcon = (level, bolt = false) => `<rect x="1.8" y="6.8" width="17.6" height="10.4" rx="3.2" ${S} stroke-width="1.6"/>`
    + `<rect x="21" y="10" width="1.8" height="4" rx="0.9"/>`
    + (level > 0 ? `<rect x="4" y="9" width="${(13.2 * level) / 100}" height="6" rx="1.5"/>` : '')
    + (bolt ? '<path d="M11.6 7.6 7.8 12.6h3l-1 3.8 4-5h-3z" fill="#000" stroke="#000" stroke-width="1.2" stroke-linejoin="round"/>' : '');
  const SYM = {
    // arrow.triangle.2.circlepath
    sync: `<path d="M4.6 10.2A7.6 7.6 0 0 1 18 7.2" ${S} stroke-width="2"/><path d="M19.4 3.6v4.8h-4.8" ${S} stroke-width="2"/>`
      + `<path d="M19.4 13.8A7.6 7.6 0 0 1 6 16.8" ${S} stroke-width="2"/><path d="M4.6 20.4v-4.8h4.8" ${S} stroke-width="2"/>`,
    // arrow.counterclockwise
    restart: `<path d="M5.3 8.4A8 8 0 1 1 4 12.8" ${S} stroke-width="2"/><path d="M4.4 3.8v5.2h5.2" ${S} stroke-width="2"/>`,
    clock: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM11 5.5h2v7.5h-2zM13 11h4.6v2H13z"/>',
    sparkle: '<path d="M12 1.5C12.7 7.6 16.4 11.3 22.5 12C16.4 12.7 12.7 16.4 12 22.5C11.3 16.4 7.6 12.7 1.5 12C7.6 11.3 11.3 7.6 12 1.5Z"/>',
    // square.dashed: a tab whose last element is in the hand
    squareDashed: `<rect x="4" y="4" width="16" height="16" rx="3.6" ${S} stroke-width="1.9" stroke-dasharray="3.4 3"/>`,
    // camera.viewfinder
    viewfinder: `<path d="M3.5 8V6a2.5 2.5 0 0 1 2.5-2.5h2M16 3.5h2A2.5 2.5 0 0 1 20.5 6v2M20.5 16v2a2.5 2.5 0 0 1-2.5 2.5h-2M8 20.5H6A2.5 2.5 0 0 1 3.5 18v-2" ${S} stroke-width="1.9"/><path d="M8.6 9.4h1.3l.9-1.3h2.4l.9 1.3h1.3c.6 0 1 .4 1 1v4.2c0 .6-.4 1-1 1H8.6c-.6 0-1-.4-1-1v-4.2c0-.6.4-1 1-1z" ${S} stroke-width="1.6"/><circle cx="12" cy="12.4" r="1.6" ${S} stroke-width="1.5"/>`,
    timer: `<circle cx="12" cy="13" r="8.2" ${S} stroke-width="2"/><path d="M12 13l3.2-3.2M12 2.6v2.6" ${S} stroke-width="2"/>`,
    cup: '<path d="M4 7.5h12.5v5.2a5.2 5.2 0 0 1-5.2 5.2h-2.1A5.2 5.2 0 0 1 4 12.7z"/><path d="M16.5 9h1.2a2.6 2.6 0 0 1 0 5.2h-1.4" fill="none" stroke="currentColor" stroke-width="1.8"/><rect x="2.5" y="19.4" width="16" height="2" rx="1"/>',
    house: '<path d="M12 2.8 1.9 11.4l1.3 1.5 1.3-1.1v8.7c0 .6.5 1 1 1h4.3v-5.8h4.4v5.8h4.3c.5 0 1-.4 1-1v-8.7l1.3 1.1 1.3-1.5-3.1-2.6V4.2h-2.6v2.4z"/>',
    people: '<circle cx="8.6" cy="7.6" r="3.4"/><path d="M2 19c0-3.7 3-6.2 6.6-6.2s6.6 2.5 6.6 6.2c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1z"/><circle cx="17" cy="8.4" r="2.8"/><path d="M16.3 13.3c3.4-.3 5.7 1.9 5.7 5.1 0 .5-.4.9-.9.9h-4.4c.1-2.5-.2-4.5-1.6-5.9z"/>',
    gear: `<path fill-rule="evenodd" d="${GEAR}"/>`,
    hand: '<path d="M7.6 11.4V4.6a1.4 1.4 0 0 1 2.8 0v5.6h.5V3.3a1.4 1.4 0 0 1 2.8 0v6.9h.5V4.4a1.4 1.4 0 0 1 2.8 0v6.8h.5V7.3a1.4 1.4 0 0 1 2.8 0v6.5c0 4.7-3.1 8-7.4 8-2.7 0-4.6-1.4-6-3.7l-3.1-5c-.8-1.2.9-2.6 2-1.5l1.8 1.9z"/>',
    check: `<path d="M5 12.6l4.6 4.6L19.2 7" ${S} stroke-width="3.2"/>`,
    plus: `<path d="M12 5v14M5 12h14" ${S} stroke-width="2.6"/>`,
    terminal: `<rect x="2.5" y="4" width="19" height="16" rx="3.5" ${S} stroke-width="1.9"/><path d="M7 9.5l3 2.5-3 2.5M12.5 15h4.5" ${S} stroke-width="1.9"/>`,
    laptop: `<rect x="4.2" y="5" width="15.6" height="10.6" rx="1.6" ${S} stroke-width="1.8"/><path d="M1.8 18.6h20.4" ${S} stroke-width="2"/>`,
    // gauge.with.needle
    gauge: `<path d="M5.4 18.6A8.8 8.8 0 1 1 18.6 18.6" ${S} stroke-width="2"/><path d="M12 13.6l4.2-4.4" ${S} stroke-width="2.2"/><circle cx="12" cy="13.6" r="2"/>`,
    // arrow.up.left.and.arrow.down.right
    fullscreen: `<path d="M13.6 10.4l6.4-6.4M14.4 4H20v5.6M10.4 13.6 4 20M4 14.4V20h5.6" ${S} stroke-width="2"/>`,
    bolt: '<path d="M13.6 1.8 4.6 13.4h6.2L9.6 22.2l9.4-12.4h-6.3z"/>',
    stop: '<rect x="5" y="5" width="14" height="14" rx="2.4"/>',
    bang: `<path d="M12 4.5v10M12 19.4v.1" ${S} stroke-width="3.4"/>`,
    // gift.fill, folder.fill, star.fill
    gift: '<path d="M3 8h8v4.5H3zM13 8h8v4.5h-8zM4.5 14H11v7.5H6A1.5 1.5 0 0 1 4.5 20zM13 14h6.5V20a1.5 1.5 0 0 1-1.5 1.5h-5z"/>'
      + `<path d="M12 7.6C10.6 4.2 7 3.2 6.4 5.4c-.5 1.8 3 2.4 5.6 2.2zM12 7.6c1.4-3.4 5-4.4 5.6-2.2.5 1.8-3 2.4-5.6 2.2z" ${S} stroke-width="1.6"/>`,
    folder: '<path d="M2 6.5A2.5 2.5 0 0 1 4.5 4h4.6l2.2 2.4h8.2A2.5 2.5 0 0 1 22 8.9v9.6a2.5 2.5 0 0 1-2.5 2.5h-15A2.5 2.5 0 0 1 2 18.5z"/>',
    star: '<path stroke="currentColor" stroke-width="1.6" stroke-linejoin="round" d="M12 2.2L14.6 9.2L22.1 9.5L16.3 14.2L18.2 21.4L12 17.3L5.8 21.4L7.7 14.2L1.9 9.5L9.4 9.2Z"/>',
    battery0: batteryIcon(0), battery25: batteryIcon(25), battery50: batteryIcon(50), battery75: batteryIcon(75), battery100: batteryIcon(100), batteryBolt: batteryIcon(100, true),
    checkFill: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM10.6 16.4l6.5-6.6-1.5-1.5-5 5-2.3-2.3-1.5 1.5z"/>',
    ring: `<circle cx="12" cy="12" r="9" ${S} stroke-width="1.8"/>`,
    grid: '<rect x="3" y="3" width="7.8" height="7.8" rx="2"/><rect x="13.2" y="3" width="7.8" height="7.8" rx="2"/><rect x="3" y="13.2" width="7.8" height="7.8" rx="2"/><rect x="13.2" y="13.2" width="7.8" height="7.8" rx="2"/>',
    layers: `<rect x="3" y="3" width="18" height="7" rx="2" ${S} stroke-width="1.9"/><rect x="3" y="13" width="7.5" height="8" rx="2" ${S} stroke-width="1.9"/><rect x="13.5" y="13" width="7.5" height="8" rx="2" ${S} stroke-width="1.9"/>`,
    palette: '<path fill-rule="evenodd" d="M12 2.2c5.5 0 9.8 3.9 9.8 8.6 0 3-2.4 5.2-5.3 5.2h-1.8c-.9 0-1.5.7-1.5 1.5 0 .4.2.7.4 1 .3.3.4.7.4 1.1 0 .9-.7 1.6-1.7 1.6C6.6 21.2 2.2 16.9 2.2 11.7 2.2 6.4 6.6 2.2 12 2.2zM7 13.2a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM9.4 8.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM14.6 8.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM17.4 12.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2z"/>',
    globe: `<circle cx="12" cy="12" r="9.2" ${S} stroke-width="1.8"/><path d="M2.8 12h18.4M12 2.8c2.6 2.6 3.8 5.6 3.8 9.2s-1.2 6.6-3.8 9.2c-2.6-2.6-3.8-5.6-3.8-9.2S9.4 5.4 12 2.8z" ${S} stroke-width="1.8"/>`,
    capsule: '<rect x="2" y="7" width="20" height="10" rx="5"/>',
    // circle.lefthalf.filled (卡片背景)
    contrast: '<path fill-rule="evenodd" d="M12 1.8a10.2 10.2 0 1 1 0 20.4a10.2 10.2 0 1 1 0-20.4zM12 3.8v16.4a8.2 8.2 0 0 0 0-16.4z"/>',
    command: `<path d="M9 9V6.5A2.5 2.5 0 1 0 6.5 9H17.5A2.5 2.5 0 1 0 15 6.5V17.5A2.5 2.5 0 1 0 17.5 15H6.5A2.5 2.5 0 1 0 9 17.5z" ${S} stroke-width="1.8"/>`,
    camera: `<path d="M3 8V5.5A2.5 2.5 0 0 1 5.5 3H8M16 3h2.5A2.5 2.5 0 0 1 21 5.5V8M21 16v2.5a2.5 2.5 0 0 1-2.5 2.5H16M8 21H5.5A2.5 2.5 0 0 1 3 18.5V16" ${S} stroke-width="1.9"/><circle cx="12" cy="12" r="3.4"/>`,
    clipboard: `<rect x="5" y="4" width="14" height="17" rx="2.5" ${S} stroke-width="1.8"/><rect x="8.5" y="2.5" width="7" height="3.5" rx="1.2"/><path d="M8.5 11h7M8.5 14.5h7M8.5 18h4" ${S} stroke-width="1.6"/>`,
    moon: '<path d="M14.5 3.2A8.6 8.6 0 1 0 20.8 15 7 7 0 0 1 14.5 3.2z"/><path d="M16 4h3.5L16 8h3.5M20 9.5h2.5L20 12.5h2.5" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/>',
    display: `<rect x="2.5" y="4" width="19" height="12.5" rx="2" ${S} stroke-width="1.8"/><path d="M8.5 20.5h7M12 16.5v4" ${S} stroke-width="1.8"/>`,
    activity: `<path d="M3 12h4l2.5-6 5 12 2.5-6h4" ${S} stroke-width="2"/>`,
    power: `<path d="M12 3v8.5M7.2 6.2a7.5 7.5 0 1 0 9.6 0" ${S} stroke-width="2"/>`,
    // The settings' sections: slider.horizontal.3, link, externaldrive.fill; eyedropper for your own colour.
    sliders: `<path d="M3 6h9.6M17.4 6H21M3 12h2.6M10.4 12H21M3 18h11.6M19.4 18H21" ${S} stroke-width="1.9"/>`
      + `<circle cx="15" cy="6" r="2.4" ${S} stroke-width="1.9"/><circle cx="8" cy="12" r="2.4" ${S} stroke-width="1.9"/><circle cx="17" cy="18" r="2.4" ${S} stroke-width="1.9"/>`,
    link: `<path d="M10.3 13.7a4 4 0 0 0 5.7 0l3.4-3.4a4 4 0 0 0-5.7-5.7l-1.5 1.5" ${S} stroke-width="2"/><path d="M13.7 10.3a4 4 0 0 0-5.7 0l-3.4 3.4a4 4 0 0 0 5.7 5.7l1.5-1.5" ${S} stroke-width="2"/>`,
    drive: '<path d="M5.4 4.5h13.2c.9 0 1.7.6 2 1.5L22 11.5H2L3.4 6c.3-.9 1.1-1.5 2-1.5z"/><path fill-rule="evenodd" d="M2 13h20v4.5a2.5 2.5 0 0 1-2.5 2.5h-15A2.5 2.5 0 0 1 2 17.5zM17.6 15.3a1.2 1.2 0 1 0 0 2.4a1.2 1.2 0 0 0 0-2.4z"/>',
    eyedropper: `<path d="M13.6 7.4l3 3-8.4 8.4-3.6.6.6-3.6z" ${S} stroke-width="1.8"/><path d="M12.4 6.2l5.4 5.4M15.2 5.6l1.9-1.9a2.1 2.1 0 0 1 3 3l-1.9 1.9" ${S} stroke-width="2"/>`,
    trash: `<path d="M4 6.5h16M9.5 6.5V4.6c0-.6.4-1 1-1h3c.6 0 1 .4 1 1v1.9M6.2 6.5l.9 12.6c.1 1 .9 1.9 2 1.9h5.8c1.1 0 1.9-.9 2-1.9l.9-12.6M10 10.5v6.5M14 10.5v6.5" ${S} stroke-width="1.8"/>`,
    sun: `<circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.4M12 19.1v2.4M2.5 12h2.4M19.1 12h2.4M5.3 5.3 7 7M17 17l1.7 1.7M5.3 18.7 7 17M17 7l1.7-1.7" ${S} stroke-width="1.9"/>`,
    person: '<circle cx="12" cy="7.5" r="4"/><path d="M4 20c0-4.2 3.6-7 8-7s8 2.8 8 7c0 .6-.4 1-1 1H5c-.6 0-1-.4-1-1z"/>',
    down: `<path d="M12 4.6v14.6M5.6 12.9 12 19.3l6.4-6.4" ${S} stroke-width="3.4"/>`,
    xmark: `<path d="M6 6l12 12M18 6 6 18" ${S} stroke-width="4"/>`,
    plusFill: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM11 7h2v4h4v2h-4v4h-2v-4H7v-2h4z"/>',
    music: '<path d="M15.6 2.4c-.6.2-1 .7-1 1.3v10.8a4.6 4.6 0 0 0-2.4-.6c-2.3 0-4.1 1.5-4.1 3.4s1.8 3.4 4.1 3.4 4.1-1.5 4.1-3.4V8.6l3.4-1.1c.6-.2 1-.7 1-1.3V2.9c0-.7-.7-1.2-1.4-1z"/>',
    tray: '<path d="M3 13.2 5.4 5.6C5.7 4.6 6.6 4 7.6 4h8.8c1 0 1.9.6 2.2 1.6l2.4 7.6V18c0 1.1-.9 2-2 2H5c-1.1 0-2-.9-2-2zm2.2-.2h4.1a2.7 2.7 0 0 0 5.4 0h4.1L16.7 6.4H7.3z"/><rect x="8" y="7.5" width="8" height="1.6" rx=".8"/><rect x="7.4" y="10" width="9.2" height="1.6" rx=".8"/>',
    photo: `<rect x="6" y="2.8" width="15.4" height="12.4" rx="2.2" ${S} stroke-width="1.7"/><path d="M3.8 7.2v10.6c0 1.2 1 2.2 2.2 2.2h12.4" ${S} stroke-width="1.7"/><path d="M8.4 13.2l3.4-3.8 2.4 2.4 1.7-1.6 3.1 3"/><circle cx="16.6" cy="6.6" r="1.4"/>`,
    // dot.radiowaves.left.and.right
    radio: `<circle cx="12" cy="12" r="2.2"/><path d="M8.2 8.2a5.4 5.4 0 0 0 0 7.6M15.8 8.2a5.4 5.4 0 0 1 0 7.6M5.3 5.3a9.5 9.5 0 0 0 0 13.4M18.7 5.3a9.5 9.5 0 0 1 0 13.4" ${S} stroke-width="1.9"/>`,
    // sparkles
    sparkles: `<path d="M10 2.5l1.7 4.8 4.8 1.7-4.8 1.7L10 15.5l-1.7-4.8L3.5 9l4.8-1.7z"/><path d="M18 13l.95 2.05L21 16l-2.05.95L18 19l-.95-2.05L15 16l2.05-.95z"/>`,
    play: `<path d="M8 5.2v13.6a1 1 0 0 0 1.53.85l10.4-6.8a1 1 0 0 0 0-1.7L9.53 4.35A1 1 0 0 0 8 5.2z"/>`,
    branch: `<circle cx="6.5" cy="5" r="2.3" ${S} stroke-width="1.9"/><circle cx="6.5" cy="19" r="2.3" ${S} stroke-width="1.9"/><circle cx="17.5" cy="7.5" r="2.3" ${S} stroke-width="1.9"/><path d="M6.5 7.3v9.4M17.5 9.8c0 4.2-11 2.6-11 6.6" ${S} stroke-width="1.9"/>`,

    // ---- What the characters say (glyphs.js): the symbol for each emoji the cores put in front ----
    // ellipsis.bubble.fill, bubble.left.fill
    bubbleDots: '<path fill-rule="evenodd" d="M12 3.5c5.2 0 9.2 3.3 9.2 7.6s-4 7.6-9.2 7.6c-1 0-2-.1-2.9-.4L5 20.5l1.1-3.6C4 15.6 2.8 13.5 2.8 11.1 2.8 6.8 6.8 3.5 12 3.5zM6.7 11.1a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0-2.6 0zM10.7 11.1a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0-2.6 0zM14.7 11.1a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0-2.6 0z"/>',
    bubble: '<path d="M12 3.5c5.2 0 9.2 3.3 9.2 7.6s-4 7.6-9.2 7.6c-1 0-2-.1-2.9-.4L5 20.5l1.1-3.6C4 15.6 2.8 13.5 2.8 11.1 2.8 6.8 6.8 3.5 12 3.5z"/>',
    // book.fill, magnifyingglass, hammer.fill, pencil, questionmark, powerplug.fill
    book: '<path d="M2.5 5.2c2.9-.9 6-.6 8.6 1v13.4c-2.6-1.4-5.7-1.7-8.6-.9zM21.5 5.2c-2.9-.9-6-.6-8.6 1v13.4c2.6-1.4 5.7-1.7 8.6-.9z"/>',
    search: `<circle cx="10.5" cy="10.5" r="6.3" ${S} stroke-width="2.4"/><path d="M15.2 15.2l5.3 5.3" ${S} stroke-width="2.8"/>`,
    hammer: '<path d="M7.8 5.6 11.6 2.8c1.8-.9 3.9-.8 5.6.3l1.3.9-1.2 1.6-1.7-.5-1.4 1.4 1.7 1.7-2.9 2.9-5.2-5.2z"/><path d="M11.4 11.4 4 18.8" fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round"/>',
    pencil: '<path d="M16.4 3.6a2 2 0 0 1 2.8 0l1.2 1.2a2 2 0 0 1 0 2.8L9 19l-4.8 1.3a.5.5 0 0 1-.6-.6L5 15z"/>',
    question: `<path d="M8.4 8.6a3.6 3.6 0 1 1 5.3 3.2c-1 .6-1.7 1.3-1.7 2.6v.8" ${S} stroke-width="2.6"/><circle cx="12" cy="19.4" r="1.6"/>`,
    plug: `<path d="M8 2.5v4.5M16 2.5v4.5" ${S} stroke-width="2.4"/><path d="M5.5 7h13v3.5a6.5 6.5 0 0 1-5 6.3v4.7h-3v-4.7a6.5 6.5 0 0 1-5-6.3z"/>`,
    // gamecontroller.fill, zzz, flag.fill, exclamationmark.triangle.fill
    pad: '<path fill-rule="evenodd" d="M7.2 6.5h9.6c2.6 0 4.6 1.8 5 4.3l.9 5.6c.3 2-1.2 3.6-3 3.6-1.1 0-2-.6-2.6-1.5l-1.3-2H8.2l-1.3 2c-.6.9-1.5 1.5-2.6 1.5-1.8 0-3.3-1.6-3-3.6l.9-5.6c.4-2.5 2.4-4.3 5-4.3zM6.7 9.4h1.6v1.4h1.4v1.6H8.3v1.4H6.7v-1.4H5.3v-1.6h1.4zM15 10.6a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0-2.2 0zM17 12.9a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0-2.2 0z"/>',
    zzz: `<path d="M3 11h6l-6 7h6M11 4h5l-5 6h5M17.5 13h3.5l-3.5 4.5h3.5" ${S} stroke-width="2.1"/>`,
    flag: `<path d="M5 21.5V3.5" ${S} stroke-width="2.2"/><path d="M6 4h11.5l-2.6 4.3 2.6 4.3H6z"/>`,
    warn: '<path fill-rule="evenodd" d="M10.3 3.4a2 2 0 0 1 3.4 0l8.4 14.6a2 2 0 0 1-1.7 3H3.6a2 2 0 0 1-1.7-3zM11 8.5h2v6.2h-2zM12 16.3a1.3 1.3 0 1 1 0 2.6a1.3 1.3 0 0 1 0-2.6z"/>',
    // alarm.fill, drop.fill, figure.arms.open, arrow.up.circle.fill
    alarm: `<path fill-rule="evenodd" d="M12 4.5a8.3 8.3 0 1 1 0 16.6a8.3 8.3 0 0 1 0-16.6zM11 8v5.6l3.8 2.3 1-1.6-2.8-1.7V8z"/><path d="M2.8 6.4 6.2 3.2M21.2 6.4l-3.4-3.2" ${S} stroke-width="2.2"/>`,
    drop: '<path d="M12 2.6c3.4 4.4 6.6 8.3 6.6 11.9a6.6 6.6 0 0 1-13.2 0C5.4 10.9 8.6 7 12 2.6z"/>',
    arms: `<circle cx="12" cy="4.6" r="2.4"/><path d="M3.8 8.4 9.2 10h5.6l5.4-1.6M12 10v5.5M12 15.5l-3 6M12 15.5l3 6" ${S} stroke-width="2.4"/>`,
    upCircle: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM12 6.4l-5 5 1.5 1.5 2.4-2.4v7.1h2.2v-7.1l2.4 2.4 1.5-1.5z"/>',
    // trophy.fill, flame.fill, calendar, shippingbox.fill, heart.fill
    trophy: `<path d="M7 3h10v6.5a5 5 0 0 1-10 0z"/><path d="M7 5H4.2v1.8a3.4 3.4 0 0 0 3.4 3.4M17 5h2.8v1.8a3.4 3.4 0 0 1-3.4 3.4" ${S} stroke-width="1.8"/><path d="M10.8 14.2h2.4v3.6h-2.4zM7.5 18.2h9V21h-9z"/>`,
    flame: '<path d="M12 2c.6 3.2 2.4 4.9 4 6.7 1.6 1.8 2.8 3.6 2.8 6.1a6.8 6.8 0 0 1-13.6 0c0-2.1.8-3.8 2.2-5.2.2 1.6.9 2.7 2 3.3-.3-3.9.8-7.6 2.6-10.9z"/>',
    calendar: `<rect x="3" y="4.5" width="18" height="16.5" rx="2.8" ${S} stroke-width="1.8"/><path d="M3 9.5h18M7.5 2.5v4M16.5 2.5v4" ${S} stroke-width="1.8"/><circle cx="8" cy="13.5" r="1.2"/><circle cx="12" cy="13.5" r="1.2"/><circle cx="16" cy="13.5" r="1.2"/><circle cx="8" cy="17.2" r="1.2"/><circle cx="12" cy="17.2" r="1.2"/>`,
    box: '<path d="M3.2 7.2 12 11.4l8.8-4.2L12 3zM3 8.6l8.2 3.9v9L3 17.4zM21 8.6l-8.2 3.9v9l8.2-4.1z"/>',
    heart: '<path d="M12 20.8 4.1 13C1.8 10.7 1.9 7 4.3 5c2.2-1.8 5.3-1.4 7.1.8l.6.7.6-.7c1.8-2.2 4.9-2.6 7.1-.8 2.4 2 2.5 5.7.2 8z"/>',
  };
  // The room's time and weather (room/window.js skyBar): sun.horizon.fill, moon.stars.fill, cloud.rain.fill,
  // snowflake, camera.macro (a blossom, for the petals), leaf.fill
  Object.assign(SYM, {
    sunHorizon: `<path d="M5.5 16.5a6.5 6.5 0 0 1 13 0z"/><path d="M2 19.5h20M12 4.5v2.4M4.6 8.6l1.7 1.7M19.4 8.6l-1.7 1.7M1.8 14h2.4M19.8 14h2.4" ${S} stroke-width="2"/>`,
    moonStars: '<path d="M13.5 4.2A8.4 8.4 0 1 0 20 16.2a6.8 6.8 0 0 1-6.5-12z"/><path d="M18.2 2.6l.7 1.6 1.6.7-1.6.7-.7 1.6-.7-1.6-1.6-.7 1.6-.7zM21 8.6l.45 1.05 1.05.45-1.05.45L21 11.6l-.45-1.05-1.05-.45 1.05-.45z"/>',
    cloudRain: `<path d="M7 14.5a4.5 4.5 0 0 1-.5-9A6 6 0 0 1 17.8 6a4.3 4.3 0 0 1-.6 8.5z"/><path d="M8 17.4 6.9 20.6M12.5 17.4l-1.1 3.2M17 17.4l-1.1 3.2" ${S} stroke-width="2"/>`,
    snowflake: `<path d="M12 2.5v19M3.8 7.25l16.4 9.5M3.8 16.75l16.4-9.5" ${S} stroke-width="2"/><path d="M9.6 4.3 12 6.7l2.4-2.4M9.6 19.7 12 17.3l2.4 2.4M3.6 10.4l3.3.9-.9 3.3M20.4 13.6l-3.3-.9.9-3.3" ${S} stroke-width="1.7"/>`,
    flower: '<circle cx="12" cy="6.6" r="3.1"/><circle cx="16.4" cy="9.8" r="3.1"/><circle cx="14.7" cy="15" r="3.1"/><circle cx="9.3" cy="15" r="3.1"/><circle cx="7.6" cy="9.8" r="3.1"/>',
    leaf: '<path d="M20.5 3.5C12 3.2 5 6.8 4.6 13.6c-.1 2 .5 3.6 1.4 4.8L3.5 21l1.2 1.1 2.5-2.6c1.2.8 2.7 1.2 4.4 1.1 6.6-.5 9.6-8 8.9-17.1z"/>',
  });
  // hand.wave.fill: the raised hand, tilted, with two lines for the wave
  SYM.wave = `<g transform="rotate(-18 12 12)">${SYM.hand}</g><path d="M3.4 7.2c.4-1.6 1.3-2.8 2.6-3.6M2 10.6c.1-1 .4-1.8.9-2.6" ${S} stroke-width="1.5"/>`;
  const ic = (n, style = '') => `<svg class="ic" viewBox="0 0 24 24" fill="currentColor"${style ? ` style="${style}"` : ''}>${SYM[n]}</svg>`;
  window.Symbols = { SYM, ic, add: (map) => Object.assign(SYM, map) };
})();
