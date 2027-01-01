(async () => {
  'use strict';
  const $ = id => document.getElementById(id);
  const data = JSON.parse($('assets').textContent);
  $('assets').remove();
  const message = $('message');
  const canvas = document.querySelector('canvas');
  const view = canvas.getContext('2d');
  const count = Eightball.answerCount(data.answers);
  const draw = Eightball.deck(data.answers);
  const rest = matchMedia('(prefers-reduced-motion: reduce)');
  const duration = [1680, 660, 660, 840, 840, 1920];
  let selected, timer;
  const load = async src => {
    const image = new Image();
    image.src = 'data:image/png;base64,' + src;
    await image.decode();
    return image;
  };
  try {
    const [rows, classic] = await Promise.all([load(data.rows), load(data.classic)]);
    function preview(frame = 0) {
      clearTimeout(timer);
      const original = selected === null;
      const x = ((original ? 0 : selected % Eightball.columns * 6) + frame) * 192;
      const y = original ? 0 : Math.floor(selected / Eightball.columns) * 208;
      view.clearRect(0, 0, 192, 208);
      view.drawImage(original ? classic : rows, x, y, 192, 208, 0, 0, 192, 208);
      if (!rest.matches && !document.hidden) {
        timer = setTimeout(() => preview((frame + 1) % 6), duration[frame]);
      }
    }
    function choose(index) {
      selected = index;
      const original = index === null;
      $('classic').setAttribute('aria-pressed', String(original));
      $('number').textContent = original ? 'Classic' : String(index + 1).padStart(2,'0') + ' / ' + count;
      const answer = original ? {first: 'WHAT IF'} : data.answers[index];
      $('answer').textContent = answer.first;
      if (answer.second) {
        const arrow = document.createElement('span');
        arrow.textContent = '→';
        $('answer').append(arrow, answer.second);
      }
      message.textContent = '';
      preview();
    }
    const busy = state => {
      for (const button of document.querySelectorAll('button')) button.disabled = state;
    };
    async function save(desktop) {
      busy(true);
      message.textContent = 'Preparing download…';
      try {
        const sheet = await Eightball.sheet(data, selected, desktop);
        const file = desktop ? await Eightball.desktopZip(data.manifest, sheet) : sheet;
        const link = document.createElement('a');
        link.href = URL.createObjectURL(file);
        link.download = desktop ? 'Eightball-Codex-Pet.zip' : 'Eightball-Web.png';
        document.body.append(link);
        link.click();
        link.remove();
        setTimeout(() => URL.revokeObjectURL(link.href), 60000);
        message.textContent = 'Download prepared. See installation steps below.';
      } catch {
        message.textContent = 'Export failed. Try opening this file in a current browser.';
      } finally {
        busy(false);
      }
    }
    $('shuffle').onclick = () => choose(draw());
    $('classic').onclick = () => choose(null);
    $('desktop').onclick = () => save(true);
    $('web').onclick = () => save(false);
    rest.addEventListener('change', () => preview());
    document.addEventListener('visibilitychange', () => preview());
    choose(draw());
    busy(false);
    if (!window.CompressionStream || !window.DecompressionStream) {
      $('desktop').disabled = $('web').disabled = true;
      message.textContent = 'To export a pet, open this file in a current browser.';
    }
  } catch {
    message.textContent = 'Preview unavailable. Reopen the complete file in a current browser.';
  }
})();
