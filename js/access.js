/* Accessibility (keyboard + screen readers) and the one-time "what this app records" notice.
   Kept apart from app.js: it only watches the page and adds what assistive technology needs. */
(function () {
  'use strict';

  /* ---- 1) Things that can be tapped must also work with a keyboard / screen reader ---- */
  var TAPPABLE = [
    '.entry-card:not(.unit-row):not(.driver-row) > .entry-top',
    '.driver-row:not(.driver-row-editing) .driver-row-info > .entry-unit',
    '.ov-row.clickable',
    '.entry-photos img',
  ].join(',');

  function decorate() {
    document.querySelectorAll(TAPPABLE).forEach(function (el) {
      if (el.getAttribute('data-kb')) return;
      el.setAttribute('data-kb', '1');
      el.setAttribute('tabindex', '0');
      el.setAttribute('role', 'button');
      if (el.classList.contains('entry-top')) el.setAttribute('aria-expanded', 'false');
    });
    document.querySelectorAll('.entry-card > .entry-top[aria-expanded]').forEach(function (el) {
      var open = el.parentNode.classList.contains('open') ? 'true' : 'false';
      if (el.getAttribute('aria-expanded') !== open) el.setAttribute('aria-expanded', open);
    });
    document.querySelectorAll('.cvp-seek:not([aria-label])').forEach(function (el) { el.setAttribute('aria-label', 'Video position'); });
    document.querySelectorAll('.field-error:not([role])').forEach(function (el) { el.setAttribute('role', 'alert'); });
  }

  var queued = false;
  new MutationObserver(function () {
    if (queued) return;
    queued = true;
    requestAnimationFrame(function () { queued = false; decorate(); });
  }).observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
  decorate();

  document.addEventListener('keydown', function (e) {
    var el = e.target;
    if (e.key === 'Escape') {
      var box = document.getElementById('photo-lightbox');
      if (box) box.classList.remove('show');
      return;
    }
    if ((e.key === 'Enter' || e.key === ' ') && el && el.getAttribute && el.getAttribute('data-kb')) {
      e.preventDefault();
      el.click();
    }
  });

  /* ---- 2) First time a driver opens the app: say plainly what gets recorded, keep their OK ---- */
  var NOTICE_VERSION = '2026-12';

  function noticeKey() { return 'ylm.notice.' + NOTICE_VERSION + '.' + state.userId; }

  function alreadyAccepted() {
    try { return localStorage.getItem(noticeKey()) === '1'; } catch (e) { return false; }
  }

  function showNotice() {
    if (document.getElementById('notice-overlay')) return;
    var wrap = document.createElement('div');
    wrap.id = 'notice-overlay';
    wrap.className = 'notice-overlay';
    wrap.innerHTML =
      '<div class="notice-card" role="dialog" aria-modal="true" aria-labelledby="notice-title">' +
        '<h2 id="notice-title">Before you start</h2>' +
        '<ul>' +
          '<li>Inspection videos are recorded <strong>with sound</strong>.</li>' +
          '<li>Your <strong>phone location</strong> is saved with each inspection, if you allow it.</li>' +
          '<li>Your fleet managers can watch the video and see your name, phone and location.</li>' +
          '<li>Record the truck or trailer only, not other people’s conversations.</li>' +
        '</ul>' +
        '<p><a href="privacy.html" target="_blank" rel="noopener">Privacy Policy</a> &middot; <a href="terms.html" target="_blank" rel="noopener">Terms of Use</a></p>' +
        '<button type="button" class="btn btn-primary btn-block" id="notice-ok">I understand and agree</button>' +
      '</div>';
    document.body.appendChild(wrap);
    var ok = document.getElementById('notice-ok');
    ok.focus();
    ok.addEventListener('click', function () {
      try { localStorage.setItem(noticeKey(), '1'); } catch (e) { /* ignore */ }
      // also kept with the account on the server, with the date
      try {
        requireSb().auth.updateUser({ data: { notice_accepted_at: new Date().toISOString(), notice_version: NOTICE_VERSION } })
          .catch(function () { /* offline: the phone still remembers it */ });
      } catch (e) { /* ignore */ }
      wrap.remove();
    });
  }

  function checkNotice() {
    var home = document.getElementById('screen-home');
    if (!home || !home.classList.contains('active')) return;
    if (typeof state === 'undefined' || state.role !== 'driver' || !state.userId) return;
    if (!alreadyAccepted()) showNotice();
  }

  var home = document.getElementById('screen-home');
  if (home) new MutationObserver(checkNotice).observe(home, { attributes: true, attributeFilter: ['class'] });
  checkNotice();
})();
