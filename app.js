(function () {
  'use strict';

  var EXAM_MINUTES = 60;
  var QUESTIONS_PER_PAGE = 5;
  var MAX_QUESTIONS = 30; // từ câu 31 trở đi là phần đáp án, không hiển thị
  var STORE_KEY = 'tntv_lop2_state_v1';
  var USER_NAME = 'Học sinh lớp 2';
  var USER_SUB = 'Trạng Nguyên Tiếng Việt';
  var IMG = 'assets/images/';

  var app = document.getElementById('app');
  var exams = (window.EXAMS || []).map(function (ex) {
    return { id: ex.id, title: ex.title, questions: ex.questions.slice(0, MAX_QUESTIONS) };
  });

  /* ---------- lưu trạng thái ---------- */
  function loadState() {
    try { return JSON.parse(localStorage.getItem(STORE_KEY)) || {}; } catch (e) { return {}; }
  }
  function saveState(s) {
    try { localStorage.setItem(STORE_KEY, JSON.stringify(s)); } catch (e) { /* bỏ qua */ }
  }
  var state = loadState();
  function examState(id) {
    if (!state[id]) state[id] = { done: false, answers: {}, endAt: null, doneAt: null };
    return state[id];
  }

  /* ---------- tiện ích ---------- */
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined && text !== null) e.textContent = text;
    return e;
  }
  function img(src, cls) {
    var i = el('img', cls); i.src = src; i.alt = ''; return i;
  }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function fmt(sec) {
    sec = Math.max(0, sec);
    return pad(Math.floor(sec / 3600)) + ' : ' + pad(Math.floor(sec / 60) % 60) + ' : ' + pad(sec % 60);
  }
  function isAnswered(v) { return v !== undefined && v !== null && String(v).trim() !== ''; }

  var cleanup = null; // dọn timer khi đổi màn hình

  /* ---------- router ---------- */
  function route() {
    if (cleanup) { cleanup(); cleanup = null; }
    app.innerHTML = '';
    var m = location.hash.match(/^#\/(de\d+)$/);
    var exam = m && exams.filter(function (x) { return x.id === m[1]; })[0];
    if (exam) showExam(exam); else showList();
  }
  window.addEventListener('hashchange', route);

  /* ---------- header (giống trang gốc) ---------- */
  function header(showBack, sub, title) {
    var bar = el('div', 'hdr');
    if (showBack) {
      var b = el('button', 'btn-back');
      b.type = 'button';
      b.appendChild(el('span', 'ic'));
      b.appendChild(document.createTextNode('Quay lại'));
      b.addEventListener('click', function () { location.hash = '#/'; });
      bar.appendChild(b);
    } else {
      bar.appendChild(el('div', 'btn-back-placeholder'));
    }
    var banner = el('div', 'banner');
    banner.appendChild(el('div', 'banner-sub', sub));
    var t = el('div', 'banner-title', title); t.title = title;
    banner.appendChild(t);
    bar.appendChild(banner);

    var user = el('div', 'user');
    var avaWrap = el('div', 'ava-wrap');
    var ava = el('div', 'ava');
    ava.appendChild(img(IMG + 'avatar.svg'));
    avaWrap.appendChild(ava);
    user.appendChild(avaWrap);
    var uText = el('div', 'u-text');
    uText.appendChild(el('div', 'u-name', USER_NAME));
    uText.appendChild(el('div', 'u-sub', USER_SUB));
    user.appendChild(uText);
    bar.appendChild(user);
    return bar;
  }

  /* ---------- màn 1: danh sách đề ---------- */
  function showList() {
    var pageEl = el('div', 'page');
    pageEl.appendChild(header(false, 'Ôn luyện thi học kì', 'Danh sách đề ôn luyện'));
    var cont = el('div', 'container');

    var doneCount = exams.filter(function (e) { return examState(e.id).done; }).length;
    var head = el('div', 'list-head');
    head.appendChild(el('h1', null, 'Đề ôn luyện Trạng Nguyên Tiếng Việt lớp 2'));
    head.appendChild(el('div', 'sum', 'Đã hoàn thành: ' + doneCount + '/' + exams.length + ' đề'));
    cont.appendChild(head);

    var grid = el('div', 'grid');
    exams.forEach(function (ex) {
      var st = examState(ex.id);
      var answered = Object.keys(st.answers).filter(function (k) { return isAnswered(st.answers[k]); }).length;
      var doing = !st.done && st.endAt && answered > 0;
      var card = el('button', 'card-exam ' + (st.done ? 'done' : doing ? 'doing' : ''));
      card.type = 'button';
      card.appendChild(el('span', 'tick', '✓'));
      card.appendChild(el('div', 'name', ex.title));
      card.appendChild(el('div', 'meta', ex.questions.length + ' câu hỏi · ' + EXAM_MINUTES + ' phút'));
      if (st.done) {
        card.appendChild(el('span', 'badge done', 'Đã hoàn thành'));
        if (st.doneAt) card.appendChild(el('div', 'meta', 'Nộp lúc ' + new Date(st.doneAt).toLocaleString('vi-VN')));
      } else if (doing) {
        card.appendChild(el('span', 'badge doing', 'Đang làm (' + answered + '/' + ex.questions.length + ')'));
      } else {
        card.appendChild(el('span', 'badge todo', 'Chưa làm'));
      }
      card.addEventListener('click', function () { location.hash = '#/' + ex.id; });
      grid.appendChild(card);
    });
    cont.appendChild(grid);
    pageEl.appendChild(cont);
    app.appendChild(pageEl);
  }

  /* ---------- màn 2: làm bài ---------- */
  function showExam(exam) {
    var st = examState(exam.id);
    var now = Date.now();
    // Làm lại đề đã nộp, hoặc lượt làm cũ đã hết giờ: bắt đầu lượt mới.
    if (st.done || !st.endAt || st.endAt <= now) {
      st.answers = {};
      st.endAt = now + EXAM_MINUTES * 60 * 1000;
      saveState(state);
    }
    var qs = exam.questions;
    var pages = [];
    var page = 0;
    var finished = false;

    var pageEl = el('div', 'page');
    pageEl.appendChild(header(true, 'Ôn luyện thi học kì', exam.title));
    var cont = el('div', 'container');
    var layout = el('div', 'layout');
    var main = el('div', 'main-col');
    var paper = el('div', 'paper');
    var list = el('div', 'q-list');
    paper.appendChild(list);
    var pager = el('div', 'pager');
    main.appendChild(paper);
    main.appendChild(pager);

    /* cột phải: đồng hồ + lưới số câu + nộp bài */
    var sideWrap = el('div', 'side-wrap');
    var side = el('div', 'side');
    var tBox = el('div', 'timer-box');
    tBox.appendChild(el('div', 'ic-time'));
    var tText = el('div', 'timer-text');
    tText.appendChild(el('div', 'timer-label', 'Còn lại'));
    var timerEl = el('div', 'timer', '00 : 00 : 00');
    tText.appendChild(timerEl);
    tBox.appendChild(tText);
    side.appendChild(tBox);

    var qgrid = el('div', 'qgrid' + (qs.length > 30 ? ' many' : ''));
    var qBtns = qs.map(function (q, i) {
      var b = el('button', 'qnum', String(i + 1));
      b.type = 'button';
      b.addEventListener('click', function () { goToQuestion(i); });
      qgrid.appendChild(b);
      return b;
    });
    side.appendChild(qgrid);
    var subRow = el('div', 'submit-row');
    var submit = el('button', 'btn-red');
    submit.type = 'button';
    submit.appendChild(el('div', 'ic-gradua'));
    submit.appendChild(document.createTextNode('Nộp bài'));
    submit.addEventListener('click', confirmSubmit);
    subRow.appendChild(submit);
    side.appendChild(subRow);
    sideWrap.appendChild(side);

    layout.appendChild(main);
    layout.appendChild(sideWrap);
    cont.appendChild(layout);
    pageEl.appendChild(cont);
    app.appendChild(pageEl);

    /* dựng 1 câu hỏi theo cấu trúc trang gốc */
    function buildQuestion(q, idx) {
      var box = el('div', 'q');
      box.dataset.idx = idx;
      box.appendChild(el('p', 'q-title', 'Câu hỏi ' + (idx + 1)));
      if (q.text) box.appendChild(el('h3', 'q-text', q.text));
      (q.images || []).forEach(function (src) { box.appendChild(img(src, 'q-img')); });

      var body = el('div', 'q-body');
      var cur = st.answers[idx];
      if (q.type === 'mc') {
        var hasImg = q.options.some(function (o) { return o.images && o.images.length; });
        var short = q.options.every(function (o) { return o.text.length <= 30; });
        var opts = el('div', 'opts' + (hasImg ? ' imgs' : short ? ' two' : ''));
        q.options.forEach(function (o) {
          var id = 'q' + idx + '_' + o.key;
          var wrap = el('div', 'opt' + (o.images && o.images.length ? ' has-img' : ''));
          var inp = el('input');
          inp.type = 'radio'; inp.name = 'q' + idx; inp.value = o.key; inp.id = id;
          inp.checked = cur === o.key;
          inp.addEventListener('change', function () { setAnswer(idx, o.key); });
          var lab = el('label');
          lab.htmlFor = id;
          lab.appendChild(el('span', 'rd'));
          var ai = el('div', 'answer_img');
          ai.appendChild(el('div', null, o.key + '.'));
          if (o.text) ai.appendChild(el('span', 'txt', o.text));
          (o.images || []).forEach(function (src) { ai.appendChild(img(src)); });
          lab.appendChild(ai);
          wrap.appendChild(inp);
          wrap.appendChild(lab);
          opts.appendChild(wrap);
        });
        body.appendChild(opts);
      } else {
        var inp2 = el('input', 'blank-input');
        inp2.type = 'text'; inp2.placeholder = 'Nhập đáp án'; inp2.autocomplete = 'off';
        inp2.value = cur || '';
        inp2.addEventListener('input', function () { setAnswer(idx, inp2.value); });
        body.appendChild(inp2);
      }
      box.appendChild(body);
      return box;
    }

    function setAnswer(idx, val) {
      if (finished) return;
      if (isAnswered(val)) st.answers[idx] = val; else delete st.answers[idx];
      saveState(state);
      refreshGrid();
    }
    function refreshGrid() {
      qBtns.forEach(function (b, i) { b.classList.toggle('answered', isAnswered(st.answers[i])); });
    }

    /* chia trang cố định: QUESTIONS_PER_PAGE câu mỗi trang */
    for (var s = 0; s < qs.length; s += QUESTIONS_PER_PAGE) {
      var chunk = [];
      for (var k = s; k < Math.min(s + QUESTIONS_PER_PAGE, qs.length); k++) chunk.push(k);
      pages.push(chunk);
    }

    function pagerButton(label, enabled, left, onClick) {
      var b = el('button', 'pbtn');
      b.type = 'button';
      b.disabled = !enabled;
      // trang gốc: nút mờ dùng disabled_arrow_left, nút đỏ dùng tnv_arrow_r (lật ngang khi trỏ trái)
      var icon = img(IMG + (enabled ? 'tnv_arrow_r.svg' : 'disabled_arrow_left.svg'), left ? 'ic-l' : 'ic-r');
      if ((left && enabled) || (!left && !enabled)) icon.classList.add('flip');
      if (left) { b.appendChild(icon); b.appendChild(document.createTextNode(label)); }
      else { b.appendChild(document.createTextNode(label)); b.appendChild(icon); }
      if (enabled) b.addEventListener('click', onClick);
      return b;
    }

    function renderPage(scrollTo) {
      list.innerHTML = '';
      pages[page].forEach(function (i) { list.appendChild(buildQuestion(qs[i], i)); });
      pager.innerHTML = '';
      pager.appendChild(pagerButton('Trang trước', page > 0, true, function () { page--; renderPage(); }));
      pager.appendChild(el('div', 'pnum', String(page + 1)));
      pager.appendChild(pagerButton('Trang sau', page < pages.length - 1, false, function () { page++; renderPage(); }));
      refreshGrid();
      if (scrollTo === undefined) window.scrollTo(0, 0);
      else scrollToQuestion(scrollTo, false);
    }

    function scrollToQuestion(i, smooth) {
      var t = list.querySelector('[data-idx="' + i + '"]');
      if (!t) return;
      var y = t.getBoundingClientRect().top + window.pageYOffset - 16;
      window.scrollTo({ top: Math.max(0, y), behavior: smooth ? 'smooth' : 'auto' });
      t.classList.remove('flash');
      void t.offsetWidth;
      t.classList.add('flash');
    }

    function goToQuestion(i) {
      var target = page;
      pages.forEach(function (p, pi) { if (p.indexOf(i) >= 0) target = pi; });
      if (target === page) { scrollToQuestion(i, true); return; }
      page = target;
      renderPage(i);
    }

    /* đồng hồ */
    function tick() {
      var left = Math.round((st.endAt - Date.now()) / 1000);
      timerEl.textContent = left > 0 ? fmt(left) : 'Hết giờ!';
      if (left <= 0 && !finished) doSubmit(true);
    }
    var timerId = setInterval(tick, 500);
    cleanup = function () { clearInterval(timerId); };

    /* hộp thoại theo kiểu trang gốc */
    function dialog(title, msgNode, buttons) {
      var ov = el('div', 'overlay');
      var d = el('div', 'dialog');
      d.appendChild(el('h2', null, title));
      var m = el('div', 'msg');
      if (typeof msgNode === 'string') m.textContent = msgNode; else m.appendChild(msgNode);
      d.appendChild(m);
      var row = el('div', 'row' + (buttons.length === 1 ? ' one' : ''));
      buttons.forEach(function (b) {
        var btn = el('button', b.fill ? 'btn-red' : 'btn-outline');
        btn.type = 'button';
        if (b.icon) btn.appendChild(el('div', b.icon));
        btn.appendChild(document.createTextNode(b.label));
        btn.addEventListener('click', function () { document.body.removeChild(ov); if (b.fn) b.fn(); });
        row.appendChild(btn);
      });
      d.appendChild(row); ov.appendChild(d); document.body.appendChild(ov);
    }
    function answeredCount() {
      return qs.filter(function (q, i) { return isAnswered(st.answers[i]); }).length;
    }
    function confirmSubmit() {
      var left = qs.length - answeredCount();
      var msg = document.createDocumentFragment();
      if (left > 0) {
        msg.appendChild(document.createTextNode('Hiện tại còn '));
        msg.appendChild(el('b', null, String(left)));
        msg.appendChild(document.createTextNode(' câu hỏi chưa hoàn thành. Bạn có muốn tiếp tục nộp bài không?'));
      } else {
        msg.appendChild(document.createTextNode('Bạn đã hoàn thành tất cả câu hỏi. Bạn có muốn nộp bài không?'));
      }
      dialog('Nộp bài', msg, [
        { label: 'Hủy', icon: 'ic-close' },
        { label: 'Nộp bài', fill: true, icon: 'ic-gradua', fn: function () { doSubmit(false); } }
      ]);
    }
    function doSubmit(timeUp) {
      finished = true;
      st.done = true; st.doneAt = Date.now();
      saveState(state);
      submit.disabled = true;
      dialog(timeUp ? 'Hết giờ!' : 'Nộp bài thành công',
        'Bạn đã trả lời ' + answeredCount() + '/' + qs.length + ' câu hỏi. Đề này đã được đánh dấu hoàn thành.',
        [{ label: 'Quay lại danh sách', fill: true, fn: function () { location.hash = '#/'; } }]);
    }

    tick();
    renderPage();
  }

  route();
})();
