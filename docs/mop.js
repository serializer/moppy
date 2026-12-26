// The mop, posed every frame. The handle leads each stroke, and the strands swing behind it.
const makeMop = (() => {
  const feet = [[17, 70], [83, 71], [28, 79], [72, 81], [39, 76], [61, 77], [50, 83]], shade = ['#fff', '#fff', '#ddf5ee', '#ddf5ee', '#fff', '#fff', '#ddf5ee'];
  const limit = (v, most) => Math.min(most, Math.max(-most, v));
  return box => {
    box.innerHTML = '<svg class="mop" viewBox="-30 -160 160 256"><g stroke-linecap="round" fill="none"><path d="M50-190V30" stroke="#f2b263" stroke-width="8"/><g stroke-width="13.4">'
      + shade.map(c => `<path class="strand" stroke="${c}"/>`).join('')
      + '</g><rect x="34.5" y="24" width="31" height="13.5" rx="6.75" fill="#0b4f45"/><g class="face"><g fill="#ff9e8f" opacity=".75"><ellipse cx="30" cy="67.5" rx="4.2" ry="2.4"/><ellipse cx="70" cy="67.5" rx="4.2" ry="2.4"/></g>'
      + [38.5, 61.5].map(x => `<g class="eye"><ellipse cx="${x}" cy="58" rx="5.2" ry="6.6" fill="#0d2f2a"/><circle cx="${x + 1.7}" cy="55.5" r="1.9" fill="#fff"/></g>`).join('')
      + '<path d="M45.2 65.4Q50 69.8 54.8 65.4" stroke="#0d2f2a" stroke-width="2.7"/></g></g></svg>';
    const svg = box.querySelector('svg'), body = svg.querySelector('g'), face = svg.querySelector('.face'), strands = [...svg.querySelectorAll('.strand')];
    let running = 0, place = 0;
    const pose = (x, tilt, sway) => {
      place = x;
      svg.style.transform = `translateX(${x.toFixed(1)}px)`; box.style.setProperty('--x', `${x.toFixed(1)}px`);
      body.setAttribute('transform', `rotate(${(7 + tilt).toFixed(2)} 50 80)`);
      face.setAttribute('transform', `translate(${(sway * .35).toFixed(2)})`);
      strands.forEach((p, i) => {
        const [x, end] = feet[i], d = x - 50, s = sway * (1 + Math.abs(d) / 60);
        p.setAttribute('d', `M${50 + d * .28} 38C${50 + d * .95} 41 ${x + s * .2} 56 ${x + s} ${end - Math.abs(sway) * .16}`);
      });
    };
    const stop = () => { cancelAnimationFrame(running); pose(0, 0, 0); svg.classList.remove('busy'); };
    stop();
    return {
      stop,
      get x() { return place; },
      get busy() { return svg.classList.contains('busy'); },
      // `path` gives the place in pixels after some seconds. Lean and swing come from how fast that changes.
      run(path, time) {
        stop();
        svg.classList.add('busy');
        const from = performance.now(), wide = svg.clientWidth * 100 / 160 || 100, speed = t => (path(t + .01) - path(t - .01)) / .02 / wide;
        const tick = now => {
          const t = Math.max(0, now - from) / 1000;
          if (t > time) return stop();
          pose(path(t), limit(speed(t) * 3.2, 17), limit(-speed(t - .07) * 6.5, 24));
          running = requestAnimationFrame(tick);
        };
        tick(from);
      },
    };
  };
})();
